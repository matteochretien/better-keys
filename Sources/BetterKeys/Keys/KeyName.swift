import AppKit

/// What to call a key in the interface.
///
/// Only keys with nothing printable behind them are listed. For letters and digits the
/// character the key produces is a better name than anything a table could hold, and it
/// follows the user's layout for free.
enum KeyName {
  private static let named: [CGKeyCode: String] = [
    0x24: "Return", 0x30: "Tab", 0x31: "Space", 0x33: "Backspace", 0x35: "Escape",
    0x47: "Clear", 0x4C: "Enter", 0x72: "Help", 0x73: "Home", 0x74: "Page Up",
    0x75: "Delete", 0x77: "End", 0x79: "Page Down",
    0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6",
    0x62: "F7", 0x64: "F8", 0x65: "F9", 0x6D: "F10", 0x67: "F11", 0x6F: "F12",
    0x7B: "←", 0x7C: "→", 0x7D: "↓", 0x7E: "↑"
  ]

  /// The name for a key, preferring the character it types when it types one.
  static func of(keyCode: CGKeyCode, characters: String?) -> String {
    if let characters, characters.count == 1,
      let first = characters.first, first.isLetter || first.isNumber {
      return characters.uppercased()
    }
    return named[keyCode] ?? "Key \(keyCode)"
  }

  /// Modifier symbols in the order macOS prints them, so a stored shortcut reads the way it
  /// would anywhere else on the system.
  static func modifierSymbols(_ flags: CGEventFlags) -> String {
    var out = ""
    if flags.contains(.maskControl) { out += "⌃" }
    if flags.contains(.maskAlternate) { out += "⌥" }
    if flags.contains(.maskShift) { out += "⇧" }
    if flags.contains(.maskCommand) { out += "⌘" }
    return out
  }
}
