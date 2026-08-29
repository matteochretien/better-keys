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
    // Driven by need rather than by one checkbox. The heuristic answers two questions --
    // should a swipe be handed back to an open overlay, and should the display stay hidden
    // under Mission Control -- and a setting that quietly does nothing because a second,
    // unrelated switch is off is worse than an experimental heuristic running.
    let neededForSwipe = settings.swipeOverride && settings.exposeDetection
    let neededForOSD = settings.showOSD && !settings.osdInMissionControl
    iss_set_overlay_detection_enabled(neededForSwipe || neededForOSD)
  }
}
