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
  /// Layer 19 is the one that appeared and vanished exactly with the overlay. Layer 14 came
  /// with it but is not required: matching on both would miss a partly built overlay.
  private static let overlayLayer = 19

  static var isOverlayActive: Bool {
    guard
      let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
        as? [[String: Any]]
    else { return false }

    return windows.contains { window in
      window[kCGWindowOwnerName as String] as? String == owner
        && window[kCGWindowLayer as String] as? Int == overlayLayer
    }
  }
}
