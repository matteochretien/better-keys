import Foundation
import IOKit
import IOKit.hidsystem

/// Reads and writes the real Caps Lock lock state, LED included.
///
/// Once the physical key is remapped it can no longer toggle the lock itself, so a short tap
/// has to be replayed here. This drives the same state macOS does — not a simulated keypress
/// — so the indicator light follows.
///
/// Needs no Accessibility or Input Monitoring grant: `IOHIDSystem` is open to any process.
enum CapsLockState {
  /// Every call is funnelled here so the tap thread never waits on IOKit. A keystroke that
  /// blocks past the tap's deadline gets the whole tap torn down by the system.
  private static let queue = DispatchQueue(label: "com.matteochretien.BetterKeys.capsLock")

  private static let connection: io_connect_t? = {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }

    var connection: io_connect_t = 0
    guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connection) == KERN_SUCCESS
    else { return nil }
    return connection
  }()

  static var isOn: Bool {
    guard let connection else { return false }
    var state = false
    guard IOHIDGetModifierLockState(connection, Int32(kIOHIDCapsLockState), &state) == KERN_SUCCESS
    else { return false }
    return state
  }

  /// Flips the lock, off the caller's thread.
  static func toggle() {
    queue.async {
      guard let connection else { return }
      var state = false
      guard IOHIDGetModifierLockState(connection, Int32(kIOHIDCapsLockState), &state) == KERN_SUCCESS
      else { return }
      IOHIDSetModifierLockState(connection, Int32(kIOHIDCapsLockState), !state)
    }
  }

  /// Clears the lock, off the caller's thread. Used when the remap is torn down: with the key
  /// remapped the lock freezes wherever it stood, and leaving it stuck on would be baffling.
  static func clear() {
    queue.async {
      guard let connection else { return }
      IOHIDSetModifierLockState(connection, Int32(kIOHIDCapsLockState), false)
    }
  }
}
