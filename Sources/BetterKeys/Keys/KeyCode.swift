import CoreGraphics

enum KeyCode {
  static let returnKey: CGKeyCode = 0x24
  static let keypadEnter: CGKeyCode = 0x4C
  static let escape: CGKeyCode = 0x35
  static let f2: CGKeyCode = 0x78
  static let delete: CGKeyCode = 0x33
  static let letterO: CGKeyCode = 0x1F
  static let upArrow: CGKeyCode = 0x7E

  /// The Hyper modifier. Not a key anyone presses on purpose: `CapsLockRemap` points the
  /// physical Caps Lock at it, because F18 exists on no Mac keyboard and so collides with
  /// nothing, while Caps Lock itself can never be held (see `CapsLockRemap`).
  static let hyper: CGKeyCode = 0x4F

  /// Keys the tap inspects. Everything else is passed straight through untouched.
  static let watched: Set<CGKeyCode> = [returnKey, keypadEnter, f2, delete]

  /// Arrows and the navigation cluster.
  private static let arrows: Set<CGKeyCode> = [0x7B, 0x7C, 0x7D, 0x7E]
  private static let navigation: Set<CGKeyCode> = [0x72, 0x73, 0x74, 0x75, 0x77, 0x79]

  /// Flags macOS puts on these keys itself when they are pressed for real. A synthetic event
  /// has to carry them too, or it does not read as the same key: an arrow without the
  /// numeric-pad flag is the case already handled for Finder's enclosing-folder command.
  static func systemFlags(for keyCode: CGKeyCode) -> CGEventFlags {
    if arrows.contains(keyCode) { return [.maskNumericPad, .maskSecondaryFn] }
    if navigation.contains(keyCode) { return [.maskSecondaryFn] }
    return []
  }

  /// Holding any of these means the user asked for a different command, so we stay out of it.
  /// The Fn flag is deliberately absent: on laptop keyboards F2 arrives with Fn held.
  static let blockingModifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
}
