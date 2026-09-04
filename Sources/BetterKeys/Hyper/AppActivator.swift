import AppKit
import ApplicationServices
import SpaceKit

/// Brings an app to the front, starting it if it is not running.
enum AppActivator {
  /// What we last asked to come forward, and when. Read and written on the main queue only.
  private static var lastActivation: (bundleIdentifier: String, at: CFAbsoluteTime)?

  /// How long a switch is given to settle before `isActive` is trusted again. Crossing a
  /// space takes a few hundred milliseconds, and for all of it the app being left still
  /// reports itself as active.
  private static let settleWindow: CFAbsoluteTime = 0.6
  /// How long an app gets to answer the window query before the answer is given up on.
  private static let axTimeout: Float = 0.25
  /// How long the space switch gets to land before the app is brought forward regardless.
  /// Well past the tens of milliseconds it takes, and short enough that a switch which never
  /// happens reads as a pause rather than as a dead key.
  private static let landingTimeout: TimeInterval = 0.3

  /// Called from the tap thread; `NSWorkspace` and `NSRunningApplication` both want the main
  /// thread, and the tap must return long before any of this finishes.
  static func activate(bundleIdentifier: String) {
    DispatchQueue.main.async {
      let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)

      if let app = running.first, hasWindow(app) {
        // A switch still in flight leaves `isActive` pointing at the app being left. Hiding on
        // that reading is the opposite of what was asked, so during the settle window a
        // shortcut can only ever bring an app forward.
        let switchInFlight = lastActivation.map {
          $0.bundleIdentifier != bundleIdentifier
            && CFAbsoluteTimeGetCurrent() - $0.at < settleWindow
        } ?? false

        // Already in front and settled: the same key that brought it here sends it away again,
        // so one key walks back and forth between two apps instead of being a no-op every
        // second press.
        if !switchInFlight, let app = running.first(where: { $0.isActive }) {
          app.hide()
          lastActivation = nil
          return
        }

        // Recorded before the jump rather than after it: the settle window is there to cover
        // the switch, and the switch starts here.
        lastActivation = (bundleIdentifier, CFAbsoluteTimeGetCurrent())
        jumpToSpace(of: bundleIdentifier) {
          app.activate(options: [.activateAllWindows])
        }
        return
      }

      // Not running, or running with every window closed -- an app whose last window was shut
      // keeps running, and if it was in front it also stays active. Both of the branches above
      // would then look like nothing happened: activating puts up no window, and hiding an app
      // with no window on screen is invisible. Opening covers both cases, because for an app
      // already running the open arrives as the reopen event a Dock click sends, which is what
      // makes the app put a window back up.
      guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
      else { return }
      let configuration = NSWorkspace.OpenConfiguration()
      configuration.activates = true
      NSWorkspace.shared.openApplication(at: url, configuration: configuration)
      lastActivation = (bundleIdentifier, CFAbsoluteTimeGetCurrent())
    }
  }

  /// Whether the app has a window at all: minimised, on another space, anywhere.
  ///
  /// The window server cannot answer this. An app keeps ordinary-looking windows of its own
  /// off screen -- Safari with every window closed still owns five -- so counting them says
  /// nothing about whether the user was left with anything.
  ///
  /// `kAXWindows` cannot answer it either, though it looks like it can. Measured on macOS 27,
  /// it lists only the windows standing on the space that is currently on screen, and returns
  /// `.success` with an empty array for every other app -- Safari one space away reports zero
  /// windows while naming the page in its title bar. That is exactly the case these shortcuts
  /// exist for, so asking it alone answered "no windows" for every app worth jumping to, and
  /// sent all of them down the reopen path where nothing switches space.
  ///
  /// `kAXMainWindow` does cross spaces, and falls to `kAXErrorNoValue` when an app genuinely
  /// has nothing up -- what the Dock, Control Center and this app itself all report. Windows
  /// are still counted first, for the app that has one but calls none of them main: Finder,
  /// whose desktop is a window.
  private static func hasWindow(_ app: NSRunningApplication) -> Bool {
    let element = AXUIElementCreateApplication(app.processIdentifier)
    // An app that has stopped answering must not take the main queue down with it.
    AXUIElementSetMessagingTimeout(element, axTimeout)

    let windows = AXElement.copyValue(element, kAXWindowsAttribute)
    if windows.error == .success, let list = windows.value as? [AnyObject], !list.isEmpty {
      return true
    }

    let main = AXElement.copyValue(element, kAXMainWindowAttribute)
    // Only an outright "there is no main window" is taken as an answer. A query that failed
    // says nothing either way, and claiming a window keeps the old behaviour instead of
    // reopening an app that has one up already.
    guard main.error == .success || main.error == .noValue else { return true }
    return AXElement.asElement(main.value) != nil
  }

  /// Puts us on the app's space, then brings the app forward.
  ///
  /// Activating an app that lives on another space makes the window server slide over to it,
  /// and that slide is the delay. Arriving first means the activation has no space left to
  /// change, so there is nothing to animate.
  ///
  /// Arriving means the space has actually changed, not that a switch was asked for.
  /// `iss_switch_to_index` posts a synthetic swipe and returns; measured on macOS 27 the
  /// window server acts on it thirty to fifty milliseconds later, in its own process.
  /// Activating inside that gap is what puts the ordinary animation back: the activation
  /// overtakes the swipe, and the window server slides across because as far as it knows the
  /// space still has to change. So the app comes forward only once the switch has landed.
  private static func jumpToSpace(of bundleIdentifier: String, then activate: @escaping () -> Void) {
    guard Settings.shared.snapshot.instantSpaceSwitch, SpaceLocator.isAvailable,
      let target = SpaceLocator.spaceIndex(forBundleIdentifier: bundleIdentifier)
    else { return activate() }

    let current = SpaceLocator.currentSpaceIndex()
    // Already here: posting a switch anyway would be a visible twitch for no reason, and
    // there is nothing to wait for.
    guard current != target, iss_switch_to_index(target) else { return activate() }

    if Settings.shared.snapshot.osdOnHyperJump {
      // Already on the main queue -- the caller hopped there before any of this ran.
      MainActor.assumeIsolated { SpaceCommands.confirm(leaving: current) }
    }
    whenSpaceBecomes(target, run: activate)
  }

  /// Runs `body` once the on-screen space is `target`, or once the wait has gone on too long.
  ///
  /// The switch is watched for rather than polled: `activeSpaceDidChange` is the documented
  /// signal, and reading the index back costs a window-server round trip each time. The index
  /// is still checked when it fires, since the notification says only that the space changed,
  /// not which one it changed to.
  private static func whenSpaceBecomes(_ target: UInt32, run body: @escaping () -> Void) {
    var observer: NSObjectProtocol?
    var finished = false

    let finish = {
      guard !finished else { return }
      finished = true
      if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
      body()
    }

    observer = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
    ) { _ in
      guard SpaceLocator.currentSpaceIndex() == target else { return }
      finish()
    }

    // A switch that never lands -- a space closed since the lookup, Mission Control swallowing
    // the swipe -- must cost a pause, not a shortcut that does nothing at all.
    DispatchQueue.main.asyncAfter(deadline: .now() + landingTimeout) { finish() }
  }
}
