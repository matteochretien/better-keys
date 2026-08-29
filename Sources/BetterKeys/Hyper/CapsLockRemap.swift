import AppKit
import Foundation
import IOKit
import IOKit.hid

/// Turns the physical Caps Lock key into F18 so that holding it becomes observable.
///
/// Caps Lock cannot be used as a held modifier as it ships: the lock toggles below the event
/// tap, and the system emits one `flagsChanged` per press and nothing at all on release — a
/// two second hold is indistinguishable from a tap. Remapped to F18 it becomes an ordinary
/// key with a real keyDown/keyUp pair, which is all `HyperKey` needs. The Caps Lock the user
/// still expects from a short tap is replayed by `CapsLockState`.
///
/// The mapping is a property of the HID device, so it does not survive a reboot, a sleep
/// cycle on some machines, or unplugging the keyboard. Everything here exists to put it back.
@MainActor
final class CapsLockRemap {
  static let shared = CapsLockRemap()

  private static let hidutil = "/usr/bin/hidutil"
  private static let capsLockUsage: UInt64 = 0x7_0000_0039
  private static let f18Usage: UInt64 = 0x7_0000_006D

  private var manager: IOHIDManager?
  private(set) var isApplied = false

  /// Keyboards left alone, by HID product name. A keyboard that already produces F18 on a
  /// held Caps Lock in its own firmware must not be remapped on top: that would consume the
  /// short tap it still sends as a real Caps Lock.
  private var excludedProductNames: Set<String> {
    Set(Settings.shared.snapshot.keyboardsExcludedFromRemap)
  }

  private init() {}

  // MARK: - Lifecycle

  func apply() {
    guard !isApplied else { return }
    isApplied = true
    reapply()
    startWatching()
  }

  /// Deliberately does its work whether or not this process is the one that set the mapping.
  /// A crash leaves the mapping behind, and the next launch is the only chance to clean it up
  /// -- so this runs unconditionally at startup when the feature is off.
  func clear() {
    isApplied = false
    stopWatching()

    // One call for every device rather than one per keyboard. This runs on the way out of a
    // SIGTERM, and five `hidutil` spawns took long enough that `open` would find the dying
    // process still listed and hand it a reopen instead of starting the new one.
    runGlobalClear()
    // With the key remapped the lock froze wherever it stood. Handing back a keyboard whose
    // Caps Lock is stuck on, with no way to see why, is worse than handing back a plain one.
    CapsLockState.clear()
  }

  /// Pushes the mapping out again. Cheap enough to call on any event that might have dropped
  /// it, and idempotent.
  func reapply() {
    guard isApplied else { return }
    let excluded = excludedProductNames
    let pairs: [[String: UInt64]] = [
      ["HIDKeyboardModifierMappingSrc": Self.capsLockUsage,
       "HIDKeyboardModifierMappingDst": Self.f18Usage]
    ]

    for name in keyboardProductNames() where !excluded.contains(name) {
      run(matching: name, pairs: pairs)
    }
  }

  /// Pushes the mapping to the keyboards that want it and takes it off the ones that do not.
  /// `reapply` alone only ever adds, so a keyboard excluded after the fact would keep the
  /// mapping it was given earlier.
  func reapplyClearingExcluded() {
    guard isApplied else { return }
    let excluded = excludedProductNames
    for name in keyboardProductNames() where excluded.contains(name) {
      run(matching: name, pairs: [])
    }
    reapply()
  }

  // MARK: - Devices

  /// Product names of every keyboard attached right now, for the settings window to offer and
  /// for `reapply` to walk.
  func keyboardProductNames() -> [String] {
    let manager = manager ?? makeManager()
    guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }

    let names = devices.compactMap { device -> String? in
      IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String
    }
    return Array(Set(names)).sorted()
  }

  private func makeManager() -> IOHIDManager {
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    IOHIDManagerSetDeviceMatchingMultiple(
      manager,
      [
        [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard]
      ] as CFArray)
    IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    self.manager = manager
    return manager
  }

  /// A keyboard plugged in after the mapping was set comes up unmapped, and so does every
  /// keyboard after a wake on some machines. Both put it back.
  private func startWatching() {
    let manager = manager ?? makeManager()

    IOHIDManagerRegisterDeviceMatchingCallback(
      manager,
      { context, _, _, _ in
        guard let context else { return }
        let remap = Unmanaged<CapsLockRemap>.fromOpaque(context).takeUnretainedValue()
        // The device is not ready to take properties the instant it matches.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
          MainActor.assumeIsolated { remap.reapply() }
        }
      },
      Unmanaged.passUnretained(self).toOpaque())

    IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.reapply() }
    }
  }

  private func stopWatching() {
    guard let manager else { return }
    IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
    IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
  }

  // MARK: - hidutil

  /// Drops the mapping from every device at once. Only used on teardown, where the goal is
  /// exactly that: no Caps Lock mapping left anywhere.
  private func runGlobalClear() {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: Self.hidutil)
    process.arguments = ["property", "--set", "{\"UserKeyMapping\":{}}"]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
    process.waitUntilExit()
  }

  /// `IOHIDDeviceSetProperty` reports success for this key and silently does nothing, so the
  /// mapping goes through the same tool the command line uses.
  private func run(matching productName: String, pairs: [[String: UInt64]]) {
    let mapping = pairs.map { pair in
      "{\"HIDKeyboardModifierMappingSrc\":\(pair["HIDKeyboardModifierMappingSrc"] ?? 0),"
        + "\"HIDKeyboardModifierMappingDst\":\(pair["HIDKeyboardModifierMappingDst"] ?? 0)}"
    }.joined(separator: ",")

    let escaped = productName.replacingOccurrences(of: "\"", with: "\\\"")
    let process = Process()
    process.executableURL = URL(fileURLWithPath: Self.hidutil)
    process.arguments = [
      "property",
      "--matching", "{\"Product\":\"\(escaped)\"}",
      "--set", "{\"UserKeyMapping\":[\(mapping)]}"
    ]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
    process.waitUntilExit()
  }
}
