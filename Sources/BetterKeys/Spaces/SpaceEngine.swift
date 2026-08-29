import Foundation
import SpaceKit

/// The settings the vendored space engine keeps in its own C globals.
///
/// They are pushed in rather than read out: `SpaceKit` holds them as static state with no way
/// to observe a change, so every settings change has to be handed over.
enum SpaceEngine {
  static func applySettings() {
    let settings = Settings.shared.snapshot
    iss_set_gesture_speed(settings.spaceGestureSpeed)
    iss_set_overlay_detection_enabled(settings.exposeDetection)
  }
}
