import AppKit
import SpaceKit

/// Carries out a space shortcut.
///
/// Everything here has to run on the main queue. The engine moves spaces by posting a
/// synthetic swipe, and those are only delivered from a running run loop — posted from the
/// tap's own thread they report success and move nothing.
@MainActor
enum SpaceCommands {
  /// Where "previous space" goes back to. Recorded before each switch we make, rather than
  /// read from the system, because nothing reports the space you just left.
  private static var previousIndex: UInt32?

  static func perform(_ action: SpaceAction) {
    let current = SpaceLocator.currentSpaceIndex()

    switch action {
    case .left, .right:
      let toward: ISSDirection = action == .left ? ISSDirectionLeft : ISSDirectionRight
      remember(current)
      guard iss_switch(toward) else { return }
      // The landing index is worked out rather than read back: the switch is in flight, and
      // reading now would report the space being left.
      if let current {
        announce(action == .left ? current &- 1 : current &+ 1)
      }

    case .lastSpace:
      guard let target = previousIndex, target != current else { return }
      remember(current)
      guard iss_switch_to_index(target) else { return }
      announce(target)

    default:
      guard let number = action.spaceNumber else { return }
      let target = UInt32(number - 1)
      guard target != current else { return }
      remember(current)
      guard iss_switch_to_index(target) else { return }
      announce(target)
    }
  }

  /// Names the space that was landed on, if the overlay is turned on.
  static func announce(_ index: UInt32) {
    SpaceOSD.shared.show(spaceIndex: index)
  }

  /// A switch that goes nowhere must not overwrite the way back.
  private static func remember(_ index: UInt32?) {
    guard let index else { return }
    previousIndex = index
  }
}
