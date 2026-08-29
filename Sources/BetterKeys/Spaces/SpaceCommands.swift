import AppKit
import SpaceKit

/// Carries out a space shortcut.
///
/// Everything here has to run on the main queue. The engine moves spaces by posting a
/// synthetic swipe, and those are only delivered from a running run loop — posted from the
/// tap's own thread they report success and move nothing.
@MainActor
enum SpaceCommands {
  /// Where "previous space" goes back to. Recorded after each switch we make, rather than
  /// read from the system, because nothing reports the space you just left.
  private static var previousIndex: UInt32?

  static func perform(_ action: SpaceAction) {
    let current = SpaceLocator.currentSpaceIndex()

    switch action {
    case .left, .right:
      guard iss_switch(action == .left ? ISSDirectionLeft : ISSDirectionRight) else { return }

    case .lastSpace:
      guard let target = previousIndex, target != current, iss_switch_to_index(target) else { return }

    default:
      guard let number = action.spaceNumber else { return }
      let target = UInt32(number - 1)
      guard target != current, iss_switch_to_index(target) else { return }
    }

    confirm(leaving: current)
  }

  /// Waits for the switch to actually land, then names where it landed.
  ///
  /// The index is no longer worked out in advance. A shortcut can be accepted and still move
  /// nothing — pressing one while Mission Control is still animating open does exactly that —
  /// and an overlay announcing a space you are not on is worse than no overlay at all. So the
  /// space is read back, and nothing is shown unless it really changed.
  ///
  /// Polled rather than waited out once: the switch is usually done within a frame, and a
  /// fixed delay long enough for the slow case would make the overlay lag in the common one.
  static func confirm(leaving previous: UInt32?, attempt: Int = 0) {
    let delays: [Double] = [0.03, 0.04, 0.05, 0.08, 0.12]
    guard attempt < delays.count else { return }

    DispatchQueue.main.asyncAfter(deadline: .now() + delays[attempt]) {
      guard let now = SpaceLocator.currentSpaceIndex() else { return }
      guard now != previous else {
        confirm(leaving: previous, attempt: attempt + 1)
        return
      }
      previousIndex = previous
      SpaceOSD.shared.show(spaceIndex: now)
    }
  }
}
