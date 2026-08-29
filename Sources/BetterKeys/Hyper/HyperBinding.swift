import CoreGraphics
import Foundation

/// What a Hyper shortcut does when it fires.
enum HyperAction: Equatable {
  /// Bring an app to the front, starting it if it is not running.
  case launch(bundleIdentifier: String, appName: String)
  /// Send a keystroke in place of the one that was pressed. This is what puts Home and End
  /// back on a keyboard whose firmware used to provide them from a Caps Lock layer.
  case keystroke(keyCode: UInt16, flags: UInt64, label: String)

  /// The right-hand column of the shortcuts table.
  var summary: String {
    switch self {
    case .launch(_, let appName): return appName
    case .keystroke(_, _, let label): return "Send \(label)"
    }
  }
}

/// One Hyper shortcut: the key that triggers it, and what it does.
///
/// The trigger's label is stored rather than derived on the fly. Turning a key code back into
/// what is printed on the cap needs the current input source, and the answer changes with the
/// layout — a binding made on AZERTY should keep reading "A" after a switch to QWERTY, since
/// it is still the same physical key that triggers it.
struct HyperBinding: Codable, Equatable, Identifiable {
  var keyCode: UInt16
  var keyLabel: String
  var action: HyperAction

  var id: UInt16 { keyCode }
  var cgKeyCode: CGKeyCode { CGKeyCode(keyCode) }

  init(keyCode: UInt16, keyLabel: String, action: HyperAction) {
    self.keyCode = keyCode
    self.keyLabel = keyLabel
    self.action = action
  }

  private enum CodingKeys: String, CodingKey {
    case keyCode, keyLabel, action
    // The shape from before shortcuts could do anything but launch an app.
    case bundleIdentifier, appName
  }

  /// Bindings written before actions existed stored the app inline. They are still readable,
  /// so turning on a newer build does not silently empty the shortcuts table.
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    keyCode = try container.decode(UInt16.self, forKey: .keyCode)
    keyLabel = try container.decode(String.self, forKey: .keyLabel)

    if let action = try container.decodeIfPresent(HyperAction.self, forKey: .action) {
      self.action = action
    } else {
      self.action = .launch(
        bundleIdentifier: try container.decode(String.self, forKey: .bundleIdentifier),
        appName: try container.decode(String.self, forKey: .appName))
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(keyCode, forKey: .keyCode)
    try container.encode(keyLabel, forKey: .keyLabel)
    try container.encode(action, forKey: .action)
  }
}

extension HyperAction: Codable {
  private enum CodingKeys: String, CodingKey {
    case kind, bundleIdentifier, appName, keyCode, flags, label
  }
  private enum Kind: String, Codable {
    case launch, keystroke
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    switch try container.decode(Kind.self, forKey: .kind) {
    case .launch:
      self = .launch(
        bundleIdentifier: try container.decode(String.self, forKey: .bundleIdentifier),
        appName: try container.decode(String.self, forKey: .appName))
    case .keystroke:
      self = .keystroke(
        keyCode: try container.decode(UInt16.self, forKey: .keyCode),
        flags: try container.decode(UInt64.self, forKey: .flags),
        label: try container.decode(String.self, forKey: .label))
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .launch(let bundleIdentifier, let appName):
      try container.encode(Kind.launch, forKey: .kind)
      try container.encode(bundleIdentifier, forKey: .bundleIdentifier)
      try container.encode(appName, forKey: .appName)
    case .keystroke(let keyCode, let flags, let label):
      try container.encode(Kind.keystroke, forKey: .kind)
      try container.encode(keyCode, forKey: .keyCode)
      try container.encode(flags, forKey: .flags)
      try container.encode(label, forKey: .label)
    }
  }
}

extension Array where Element == HyperBinding {
  /// Bindings are looked up on the tap thread for every key pressed while Hyper is held, so
  /// the linear scan is turned into a dictionary once per settings change instead.
  func indexedByKeyCode() -> [CGKeyCode: HyperBinding] {
    reduce(into: [:]) { $0[$1.cgKeyCode] = $1 }
  }
}
