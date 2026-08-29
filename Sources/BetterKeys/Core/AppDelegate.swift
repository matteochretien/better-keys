import AppKit
import ApplicationServices

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, AppCoordinating {
  private let menuBarController = MenuBarController()
  private let settingsWindowController = SettingsWindowController()
  private var permissionTimer: Timer?
  private var signalSources: [DispatchSourceSignal] = []

  /// Reopens that land in the first moments of our own launch belong to that launch, whoever
  /// started it. A user asking for the window can only do so once we are already running.
  private var isStartingUp = true

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)

    FinderWatcher.shared.start()
    menuBarController.delegate = self
    settingsWindowController.delegate = self
    menuBarController.setup()

    requestAccessibilityPermission()
    startTapIfPermitted()
    syncHyperRemap()
    SpaceEngine.applySettings()

    NotificationCenter.default.addObserver(
      forName: .settingsDidChange, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        self?.syncHyperRemap()
        SpaceEngine.applySettings()
        KeyTap.shared.reconfigure()
      }
    }
    installTerminationHandlers()

    // Only the very first launch puts the window on screen by itself. Every later one stays
    // silent, because there is no telling apart a launch the user made from the one macOS
    // performs at login or after a restart -- and guessing wrong means a window at every
    // startup. Launching the app again brings the window back.
    if Self.consumeFirstLaunch() {
      showSettingsWindow()
    }

    // If the reopen that comes with a launch never arrives, stop waiting for it, so a reopen
    // minutes later still opens the window.
    Timer.scheduledTimer(withTimeInterval: Constants.launchQuietWindow, repeats: false) {
      [weak self] _ in
      Task { @MainActor in self?.isStartingUp = false }
    }
  }

  /// Launching an app that is already running reopens it instead of starting a second copy.
  /// That is the way back to the settings window once the menu bar icon is hidden.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    // Every launch comes with a reopen of its own, and at login or after a restart that one
    // would put the window on screen unasked. Only the first one belongs to the launch;
    // anything later is the user asking for the window.
    if isStartingUp {
      isStartingUp = false
      return false
    }
    showSettingsWindow()
    return true
  }

  /// True once, on the first launch after installing. The app has nothing to say on any
  /// launch after that, so it says nothing.
  private static func consumeFirstLaunch() -> Bool {
    let defaults = UserDefaults.standard
    guard !defaults.bool(forKey: Constants.hasLaunchedKey) else { return false }
    defaults.set(true, forKey: Constants.hasLaunchedKey)
    return true
  }

  func applicationWillTerminate(_ notification: Notification) {
    permissionTimer?.invalidate()
    KeyTap.shared.stop()
    // The remap outlives the process that set it. Leaving without undoing it hands back a
    // keyboard whose Caps Lock does nothing at all.
    CapsLockRemap.shared.clear()
  }

  // MARK: - Hyper key

  /// The remap is global to the machine, so it is held only while the feature is on.
  private func syncHyperRemap() {
    if Settings.shared.snapshot.hyperEnabled {
      CapsLockRemap.shared.apply()
    } else {
      CapsLockRemap.shared.clear()
    }
  }

  /// `applicationWillTerminate` does not run for a signal, and `killall` sends one. Without
  /// this, quitting the app from a terminal leaves Caps Lock dead until it is put back by
  /// hand -- which is exactly the failure that is hardest to trace back to this app.
  ///
  /// A crash still leaks the mapping. Nothing in-process can cover that; the settings window
  /// says so, and the fix is to relaunch and turn the switch off.
  private func installTerminationHandlers() {
    for code in [SIGTERM, SIGINT, SIGHUP] {
      signal(code, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: code, queue: .main)
      source.setEventHandler {
        MainActor.assumeIsolated { CapsLockRemap.shared.clear() }
        exit(0)
      }
      source.resume()
      signalSources.append(source)
    }
  }

  func showSettingsWindow() {
    settingsWindowController.show()
  }

  // MARK: - Permission

  /// Prompting when already trusted is a no-op, so this can run on every launch.
  private func requestAccessibilityPermission() {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
    _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
  }

  /// The tap can only be installed once the user grants Accessibility, which happens outside
  /// the app and with no notification, so poll until it takes.
  private func startTapIfPermitted() {
    if KeyTap.shared.start() {
      permissionTimer?.invalidate()
      permissionTimer = nil
      refreshSurfaces()
      return
    }
    schedulePermissionCheck()
  }

  private func schedulePermissionCheck() {
    guard permissionTimer == nil else { return }
    permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
      Task { @MainActor in
        self?.startTapIfPermitted()
      }
    }
  }

  func recheckAccessibilityPermission() {
    // Permission can also be revoked, which kills the tap; any moment a surface is shown is
    // a good moment to notice either direction.
    if !AXIsProcessTrusted(), KeyTap.shared.isRunning {
      KeyTap.shared.stop()
      schedulePermissionCheck()
    } else if !KeyTap.shared.isRunning {
      startTapIfPermitted()
    }
  }

  private func refreshSurfaces() {
    menuBarController.refresh()
    settingsWindowController.refresh()
  }
}
