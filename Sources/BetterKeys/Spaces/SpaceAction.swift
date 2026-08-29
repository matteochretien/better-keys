import CoreGraphics
import Foundation

/// Everything a space shortcut can do.
enum SpaceAction: String, Codable, CaseIterable {
  case left
  case right
  case lastSpace
  case space1, space2, space3, space4, space5
  case space6, space7, space8, space9, space10

  var displayName: String {
    switch self {
    case .left: return "Move left"
    case .right: return "Move right"
    case .lastSpace: return "Previous space"
    default: return "Go to space \(spaceNumber ?? 0)"
    }
  }

  /// 1-based number for the direct-access actions, nil for the rest.
  var spaceNumber: Int? {
    guard rawValue.hasPrefix("space") else { return nil }
    return Int(rawValue.dropFirst("space".count))
  }

  /// Only the two directional shortcuts ship bound.
  ///
  /// The direct-access ones are left empty on purpose: their natural keys are the digits, and
  /// macOS already spends ⌃1…⌃9 on its own space switching. Binding those by default would
  /// mean two systems answering the same press on a fresh install, which is the confusing
  /// case rather than the convenient one.
  var defaultHotkey: SpaceHotkey? {
    switch self {
    case .left: return .defaultLeft
    case .right: return .defaultRight
    default: return nil
    }
  }
}
