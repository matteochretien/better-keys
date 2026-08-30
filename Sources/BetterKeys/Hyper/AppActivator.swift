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

        jumpToSpace(of: bundleIdentifier)
        app.activate(options: [.activateAllWindows])
        lastActivation = (bundleIdentifier, CFAbsoluteTimeGetCurrent())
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
  /// nothing about whether the user was left with anything. The Accessibility tree lists only
  /// the real ones.
  private static func hasWindow(_ app: NSRunningApplication) -> Bool {
    let element = AXUIElementCreateApplication(app.processIdentifier)
    // An app that has stopped answering must not take the main queue down with it.
    AXUIElementSetMessagingTimeout(element, axTimeout)
    let (value, error) = AXElement.copyValue(element, kAXWindowsAttribute)
    // A query that failed says nothing either way. Claiming a window keeps the old behaviour
    // instead of reopening an app that has one up already.
    guard error == .success, let windows = value as? [AnyObject] else { return true }
    return !windows.isEmpty
  }

  /// Puts us on the app's space before activating it.
  ///
  /// Activating an app that lives on another space makes the window server slide over to it,
  /// and that slide is the delay. Arriving first means the activation has no space left to
  /// change, so there is nothing to animate.
  private static func jumpToSpace(of bundleIdentifier: String) {
    guard Settings.shared.snapshot.instantSpaceSwitch, SpaceLocator.isAvailable else { return }
    guard let target = SpaceLocator.spaceIndex(forBundleIdentifier: bundleIdentifier) else { return }
    let current = SpaceLocator.currentSpaceIndex()
    // Already here: posting a switch anyway would be a visible twitch for no reason.
    guard current != target, iss_switch_to_index(target) else { return }
    guard Settings.shared.snapshot.osdOnHyperJump else { return }
    // Already on the main queue -- the caller hopped there before any of this ran.
    MainActor.assumeIsolated { SpaceCommands.confirm(leaving: current) }
  }
}
