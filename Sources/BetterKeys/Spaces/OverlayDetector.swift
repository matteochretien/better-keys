import AppKit

/// Whether Mission Control or Exposé is on screen.
///
/// Replaces the engine's own detector, which looks for a Dock window on layer 18 — the shape
/// Mission Control had on an older macOS. Measured on macOS 27, the Dock's layers never move:
/// the overlay is drawn by **WindowManager**, which puts up windows on layers 14 and 19 for
/// the duration and takes them away afterwards.
///
/// Still a heuristic, and still labelled experimental for that reason: it reads a private
/// arrangement that Apple can change again without notice. It fails toward "no overlay",
/// which costs a stray overlay rather than a swipe that stops working.
enum OverlayDetector {
  private static let owner = "WindowManager"

  /// The lowest layer the overlay uses. Measured on macOS 27, WindowManager owns nothing at
  /// or above it until Mission Control opens.
  ///
  /// Layer 14 is the marker rather than 19, which is the mistake this replaces. Layer 19
  /// **drops out for about a tenth of a second every time the space changes inside Mission
  /// Control**, so a check landing in that gap reported no overlay -- and the overlay's own
  /// read-back lands there often. Layer 14 is up from before 19 appears until after it goes.
  private static let lowestOverlayLayer = 14

  static var isOverlayActive: Bool {
    guard
      let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
        as? [[String: Any]]
    else { return false }

    return windows.contains { window in
      window[kCGWindowOwnerName as String] as? String == owner
        && (window[kCGWindowLayer as String] as? Int ?? 0) >= lowestOverlayLayer
    }
  }
}
