import Foundation

/// The named animation speeds, with upstream's values.
///
/// The scale is not linear and not close to it: the four slower steps sit within forty points
/// of each other, then "Instant" jumps to twenty-five times the fastest of them. Anything
/// above roughly a couple of hundred is already instant, which is why a plain linear slider
/// over a wide range appears to do nothing at all.
enum SpacePreset: String, CaseIterable {
  case normal, fast, faster, fastest, instant

  var name: String {
    switch self {
    case .normal: return "Normal"
    case .fast: return "Fast"
    case .faster: return "Faster"
    case .fastest: return "Fastest"
    case .instant: return "Instant"
    }
  }

  var value: Double {
    switch self {
    case .normal: return 40
    case .fast: return 50
    case .faster: return 60
    case .fastest: return 80
    case .instant: return 2000
    }
  }

  static let slowest: Double = 40
  static let quickest: Double = 2000

  /// The preset a stored speed corresponds to, or nil when it sits between two of them.
  static func matching(_ speed: Double) -> SpacePreset? {
    allCases.first { abs($0.value - speed) < 0.5 }
  }

  /// Slider position for a speed, on a logarithmic scale.
  ///
  /// Linear travel would spend all but the first two percent of the track inside "Instant".
  static func position(for speed: Double) -> Double {
    let clamped = min(max(speed, slowest), quickest)
    return log(clamped / slowest) / log(quickest / slowest)
  }

  static func speed(atPosition position: Double) -> Double {
    slowest * pow(quickest / slowest, min(max(position, 0), 1))
  }
}
