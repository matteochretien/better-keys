import CoreGraphics
import Foundation

/// A key combination that moves one space sideways.
struct SpaceHotkey: Codable, Equatable {
  var keyCode: UInt16
  var flags: UInt64
  var label: String

  static let defaultLeft = SpaceHotkey(
    keyCode: 0x7B, flags: CGEventFlags.maskControl.rawValue, label: "⌃←")
  static let defaultRight = SpaceHotkey(
    keyCode: 0x7C, flags: CGEventFlags.maskControl.rawValue, label: "⌃→")

  /// Whether a key press is this shortcut.
  ///
  /// Only the four writing modifiers are compared. Caps Lock rides along on every event while
  /// the lock is on, and the numeric-pad and function flags are properties of the arrow keys
  /// themselves — matching on any of those would make the shortcut work only sometimes.
  func matches(keyCode pressed: CGKeyCode, flags eventFlags: CGEventFlags) -> Bool {
    guard UInt16(pressed) == keyCode else { return false }
    let considered: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
    return eventFlags.intersection(considered) == CGEventFlags(rawValue: flags).intersection(considered)
  }
}
