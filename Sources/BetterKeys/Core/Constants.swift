import CoreGraphics
import Foundation

enum Constants {
  static let appName = "Better Keys"
  static let finderBundleID = "com.apple.finder"

  /// Stamped onto every event we inject so the tap recognises and ignores its own output.
  static let syntheticEventMarker: Int64 = 0x4246_524E

  /// The tap callback runs on a deadline: block for too long and the system tears the tap
  /// down entirely. Accessibility queries get a budget well under that.
  static let axMessagingTimeout: Float = 0.15

  /// How far up the Accessibility tree to look for an enclosing sheet before giving up.
  static let maxAncestorWalk = 12

  /// How long after a launch a reopen still counts as part of that launch rather than as the
  /// user asking for the settings window.
  static let launchQuietWindow: TimeInterval = 5

  /// Marks that the app has been launched at least once, so the settings window shows itself
  /// on the first launch only.
  static let hasLaunchedKey = "hasLaunched"

  /// Wide enough for the longest switch label without wrapping it.
  static let settingsWindowWidth: CGFloat = 460

  /// Below this, a Hyper press with nothing pressed during it counts as a tap and replays
  /// Caps Lock. Above it the user meant to hold, thought better of it, and would not thank us
  /// for flipping their Caps Lock.
  static let hyperTapThreshold: CFAbsoluteTime = 0.5

  /// Upstream's on-screen display durations, in milliseconds.
  static let osdDurations = [100, 200, 300, 500, 750, 1000]

  static let accessibilitySettingsURL =
    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
}
