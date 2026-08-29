import AppKit

/// Which space a running app's windows are on.
///
/// There is no public API for this. The window server answers through SkyLight, whose symbols
/// are resolved at run time rather than linked: they are private, and a missing one has to
/// mean "this feature is off" instead of an app that will not launch.
///
/// The indexing here deliberately mirrors `SpaceKit`'s: the spaces of the display holding the
/// cursor, in the order the window server lists them, counting every entry that carries an
/// `id64`. A different rule would still produce a number, and the jump would land on the
/// wrong space.
enum SpaceLocator {
  private typealias MainConnectionFn = @convention(c) () -> Int32
  private typealias CopySpacesForWindowsFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
  private typealias CopyManagedDisplaySpacesFn = @convention(c) (Int32, CFString?) -> Unmanaged<CFArray>?

  /// Every space, visible or not.
  private static let allSpacesMask: Int32 = 7

  private static let handle: UnsafeMutableRawPointer? = dlopen(
    "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)

  private static func symbol<T>(_ names: [String], as type: T.Type) -> T? {
    guard let handle else { return nil }
    for name in names {
      if let pointer = dlsym(handle, name) {
        return unsafeBitCast(pointer, to: type)
      }
    }
    return nil
  }

  // The SLS names are the current ones; the CGS names are the same functions under the older
  // spelling, still exported.
  private static let mainConnection = symbol(
    ["SLSMainConnectionID", "CGSMainConnectionID"], as: MainConnectionFn.self)
  private static let copySpacesForWindows = symbol(
    ["SLSCopySpacesForWindows", "CGSCopySpacesForWindows"], as: CopySpacesForWindowsFn.self)
  private static let copyManagedDisplaySpaces = symbol(
    ["SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces"], as: CopyManagedDisplaySpacesFn.self)

  /// True when every symbol this needs resolved. The feature hides itself when it does not.
  static var isAvailable: Bool {
    mainConnection != nil && copySpacesForWindows != nil && copyManagedDisplaySpaces != nil
  }

  /// Zero-based index of the space showing `bundleIdentifier`'s windows, or nil when the app
  /// has no ordinary window, its space cannot be read, or it is already on the current one.
  static func spaceIndex(forBundleIdentifier bundleIdentifier: String) -> UInt32? {
    guard let mainConnection, let copySpacesForWindows else { return nil }
    let connection = mainConnection()
    guard connection != 0 else { return nil }

    let pids = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
      .map(\.processIdentifier)
    guard !pids.isEmpty else { return nil }

    let windows = windowNumbers(forPIDs: Set(pids))
    guard !windows.isEmpty else { return nil }

    let numbers = windows.map { NSNumber(value: $0) } as CFArray
    guard let spaces = copySpacesForWindows(connection, allSpacesMask, numbers)?
      .takeRetainedValue() as? [UInt64], !spaces.isEmpty
    else { return nil }

    let ordered = orderedSpaceIDs(connection: connection)
    // An app can have windows on several spaces. The first in display order is the one the
    // window server would have brought us to anyway.
    for (index, spaceID) in ordered.enumerated() where spaces.contains(spaceID) {
      return UInt32(index)
    }
    return nil
  }

  /// Zero-based index of the space on screen right now.
  static func currentSpaceIndex() -> UInt32? {
    guard let mainConnection else { return nil }
    let connection = mainConnection()
    guard connection != 0 else { return nil }

    guard let display = cursorDisplayUUID(),
      let displays = copyManagedDisplaySpaces?(connection, display)?.takeRetainedValue()
        as? [[String: Any]] ?? copyManagedDisplaySpaces?(connection, nil)?.takeRetainedValue()
        as? [[String: Any]]
    else { return nil }

    for entry in displays {
      let ordered = spaceIDs(in: entry)
      guard
        let current = entry["Current Space"] as? [String: Any],
        let currentID = current["id64"] as? UInt64,
        let index = ordered.firstIndex(of: currentID)
      else { continue }
      return UInt32(index)
    }
    return nil
  }

  // MARK: - Pieces

  /// Ordinary windows only. Layer 0 excludes menus, popovers and the shadow windows apps keep
  /// off screen, none of which say anything about where the app actually lives.
  private static func windowNumbers(forPIDs pids: Set<pid_t>) -> [UInt32] {
    guard
      let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]
    else { return [] }

    return list.compactMap { window in
      guard
        let pid = window[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
        let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
        let number = window[kCGWindowNumber as String] as? UInt32
      else { return nil }
      return number
    }
  }

  private static func orderedSpaceIDs(connection: Int32) -> [UInt64] {
    guard let copyManagedDisplaySpaces else { return [] }
    let display = cursorDisplayUUID()
    let displays = (copyManagedDisplaySpaces(connection, display)?.takeRetainedValue()
      as? [[String: Any]])
      ?? (copyManagedDisplaySpaces(connection, nil)?.takeRetainedValue() as? [[String: Any]])
    guard let displays else { return [] }
    // With one display this is the only entry; with several, the cursor's display was asked
    // for by identifier and comes back alone.
    return displays.first.map(spaceIDs(in:)) ?? []
  }

  private static func spaceIDs(in displayEntry: [String: Any]) -> [UInt64] {
    guard let spaces = displayEntry["Spaces"] as? [[String: Any]] else { return [] }
    return spaces.compactMap { $0["id64"] as? UInt64 }
  }

  /// The switch itself acts on the display holding the cursor, so the lookup has to agree.
  private static func cursorDisplayUUID() -> CFString? {
    let location = NSEvent.mouseLocation
    guard let screen = NSScreen.screens.first(where: { NSMouseInRect(location, $0.frame, false) })
      ?? NSScreen.main,
      let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    else { return nil }

    guard let uuid = CGDisplayCreateUUIDFromDisplayID(CGDirectDisplayID(number.uint32Value))?
      .takeRetainedValue()
    else { return nil }
    return CFUUIDCreateString(nil, uuid)
  }
}
