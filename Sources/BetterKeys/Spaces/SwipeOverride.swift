import AppKit
import SpaceKit

/// Turns a two-finger horizontal swipe into an instant space switch.
///
/// A Swift rewrite of the state machine upstream runs inside its own event tap, so that this
/// app keeps the single tap it argues for everywhere else. Only the switch itself is left to
/// the C, which is the part worth not reimplementing.
///
/// The event fields involved are undocumented and addressed by number; the names and values
/// are upstream's.
final class SwipeOverride {
  static let shared = SwipeOverride()

  enum Decision {
    case passThrough
    case swallow
  }

  /// CGEventType values these gestures arrive as.
  static let gestureEventType = CGEventType(rawValue: 29)!
  static let dockControlEventType = CGEventType(rawValue: 30)!

  private enum Field {
    static let cgsEventType = CGEventField(rawValue: 55)!
    static let gestureHIDType = CGEventField(rawValue: 110)!
    static let swipeMotion = CGEventField(rawValue: 123)!
    static let swipeProgress = CGEventField(rawValue: 124)!
    static let swipeVelocityX = CGEventField(rawValue: 129)!
    static let phase = CGEventField(rawValue: 132)!
  }

  private enum Phase {
    static let began: Int64 = 1
    static let changed: Int64 = 2
    static let ended: Int64 = 4
    static let cancelled: Int64 = 8
  }

  private static let dockSwipeHIDType: Int64 = 23
  private static let horizontalMotion: Int64 = 1

  /// Touched only on the tap thread.
  private var isTracking = false
  private var hasFired = false

  private init() {}

  /// Forgotten when the tap goes down mid-gesture, so a stale "tracking" state cannot swallow
  /// the next real swipe.
  func reset() {
    isTracking = false
    hasFired = false
  }

  func handle(type: CGEventType, event: CGEvent) -> Decision {
    let cgsType = event.getIntegerValueField(Field.cgsEventType)

    // Real trackpad gestures come from the HID kernel with no source pid. Anything with one
    // is synthetic -- including the swipes this app posts to do the switching, which would
    // otherwise drive the machine in circles.
    guard event.getIntegerValueField(.eventSourceUnixProcessID) == 0 else { return .passThrough }

    if type == Self.gestureEventType || cgsType == 29 {
      // Companion events belonging to a swipe we already claimed.
      return isTracking ? .swallow : .passThrough
    }

    guard type == Self.dockControlEventType || cgsType == 30 else { return .passThrough }
    guard event.getIntegerValueField(Field.gestureHIDType) == Self.dockSwipeHIDType else {
      return .passThrough
    }
    guard event.getIntegerValueField(Field.swipeMotion) == Self.horizontalMotion else {
      return .passThrough
    }

    switch event.getIntegerValueField(Field.phase) {
    case Phase.began:
      // Mission Control and Exposé answer swipes themselves, and taking them over there
      // would strand the user inside an overlay they cannot navigate.
      if Settings.shared.snapshot.exposeDetection, OverlayDetector.isOverlayActive {
        return .passThrough
      }
      isTracking = true
      hasFired = false
      return .swallow

    case Phase.changed:
      guard isTracking else { return .passThrough }
      if !hasFired {
        let progress = event.getDoubleValueField(Field.swipeProgress)
        if progress != 0 {
          hasFired = true
          switchSpace(progress > 0 ? .right : .left)
        }
      }
      return .swallow

    case Phase.ended:
      guard isTracking else { return .passThrough }
      // A flick can be over before any progress was reported; the parting velocity is then
      // the only thing that says which way it went.
      if !hasFired {
        let velocity = event.getDoubleValueField(Field.swipeVelocityX)
        if velocity != 0 {
          hasFired = true
          switchSpace(velocity > 0 ? .right : .left)
        }
      }
      isTracking = false
      hasFired = false
      return .swallow

    case Phase.cancelled:
      isTracking = false
      hasFired = false
      return .swallow

    default:
      return isTracking ? .swallow : .passThrough
    }
  }

  /// The switch is posted from the main queue: the synthetic swipe that performs it is only
  /// delivered from a running run loop, and the tap thread has none.
  private func switchSpace(_ action: SpaceAction) {
    DispatchQueue.main.async { SpaceCommands.perform(action) }
  }
}
