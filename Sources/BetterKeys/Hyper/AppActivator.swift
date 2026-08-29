import AppKit
import SpaceKit

/// Brings an app to the front, starting it if it is not running.
enum AppActivator {
  /// What we last asked to come forward, and when. Read and written on the main queue only.
  private static var lastActivation: (bundleIdentifier: String, at: CFAbsoluteTime)?

  /// How long a switch is given to settle before `isActive` is trusted again. Crossing a
  /// space takes a few hundred milliseconds, and for all of it the app being left still
  /// reports itself as active.
  private static let settleWindow: CFAbsoluteTime = 0.6
  /// Called from the tap thread; `NSWorkspace` and `NSRunningApplication` both want the main
  /// thread, and the tap must return long before any of this finishes.
  static func activate(bundleIdentifier: String) {
    DispatchQueue.main.async {
      let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)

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

      if let app = running.first {
        jumpToSpace(of: bundleIdentifier)
        app.activate(options: [.activateAllWindows])
        lastActivation = (bundleIdentifier, CFAbsoluteTimeGetCurrent())
        return
      }

      guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
      else { return }
      let configuration = NSWorkspace.OpenConfiguration()
      configuration.activates = true
      NSWorkspace.shared.openApplication(at: url, configuration: configuration)
      lastActivation = (bundleIdentifier, CFAbsoluteTimeGetCurrent())
    }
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
