import AppKit
import ServiceManagement

/// Login-item registration, shared by the menu and the settings window.
@MainActor
enum LaunchAtLogin {
  static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

  static func toggle(presentingFailureFrom window: NSWindow?) {
    do {
      if isEnabled {
        try SMAppService.mainApp.unregister()
      } else {
        try SMAppService.mainApp.register()
      }
    } catch {
      presentFailure(error, from: window)
    }
  }

  private static func presentFailure(_ error: Error, from window: NSWindow?) {
    let alert = NSAlert()
    alert.messageText = "Couldn't change the login item"
    alert.informativeText =
      """
      \(error.localizedDescription)

      Login items only work for an app in a permanent location, such as /Applications.
      """
    alert.alertStyle = .warning

    if let window, window.isVisible {
      alert.beginSheetModal(for: window)
    } else {
      NSApp.activate(ignoringOtherApps: true)
      alert.runModal()
    }
  }
}
