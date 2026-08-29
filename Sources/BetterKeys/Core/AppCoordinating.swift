import Foundation

/// What the menu bar and the settings window need from the app itself. Both surfaces show
/// the same switches and the same permission state, and neither owns the other.
@MainActor
protocol AppCoordinating: AnyObject {
  /// Accessibility can be granted or revoked at any time, from outside the app and without
  /// notice. Any moment the user looks at a surface is a good moment to look again.
  func recheckAccessibilityPermission()

  func showSettingsWindow()
}
