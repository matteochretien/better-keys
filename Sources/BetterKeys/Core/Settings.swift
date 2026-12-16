import Foundation

extension Notification.Name {
  /// Posted on the main queue after any switch changes, from wherever it was flipped.
  static let settingsDidChange = Notification.Name("com.matteochretien.BetterKeys.settingsDidChange")
}

/// The user-facing switches. The event tap reads these on its own thread for every
/// keystroke, so they live behind a lock rather than being read from UserDefaults directly.
final class Settings {
  static let shared = Settings()

  struct Snapshot {
    var isEnabled: Bool
    var f2Renames: Bool
    var returnOpens: Bool
    var backspaceGoesUp: Bool
    /// Whether Backspace also goes up a folder inside an Open or Save dialog. This is the
    /// switch that decides whether Accessibility is consulted for keys pressed outside
    /// Finder at all, which is why it is its own switch rather than part of `backspaceGoesUp`.
    var fileDialogKeys: Bool
    var showMenuBarIcon: Bool
    var hyperEnabled: Bool
    var instantSpaceSwitch: Bool
    /// Velocity handed to the synthetic swipe. Higher is faster; high enough is instant.
    var spaceGestureSpeed: Double
    var exposeDetection: Bool
    var spaceHotkeysEnabled: Bool
    /// Keyed by `SpaceAction.rawValue`. Absent means the action has no shortcut.
    var spaceHotkeys: [String: SpaceHotkey]
    var swipeOverride: Bool
    var showOSD: Bool
    var osdDurationMs: Int
    var osdInMissionControl: Bool
    /// Whether a Hyper shortcut that crosses a space announces where it landed.
    /// Separate from the space shortcuts: wanting the overlay when you move between
    /// spaces on purpose, and not when an app simply comes forward, is reasonable.
    var osdOnHyperJump: Bool
    var hyperBindings: [HyperBinding]
    /// Keyboards the Caps Lock remap leaves alone, by HID product name.
    var keyboardsExcludedFromRemap: [String]
  }

  private enum Key: String {
    case isEnabled
    case f2Renames
    case returnOpens
    case backspaceGoesUp
    case fileDialogKeys
    case showMenuBarIcon
    case hyperEnabled
    case instantSpaceSwitch
    case spaceGestureSpeed
    case exposeDetection
    case spaceHotkeysEnabled
    case spaceHotkeys
    case swipeOverride
    case showOSD
    case osdDurationMs
    case osdInMissionControl
    case osdOnHyperJump
    case hyperBindings
    case keyboardsExcludedFromRemap

    /// Every switch that ships on except the Hyper key, which remaps the keyboard for the
    /// whole machine. A feature with that reach asks first rather than arriving turned on.
    static let onByDefault: [Key] = [
      .isEnabled, .f2Renames, .returnOpens, .backspaceGoesUp, .fileDialogKeys, .showMenuBarIcon,
    ]
  }

  private let lock = NSLock()
  private var storage: Snapshot

  private init() {
    let defaults = UserDefaults.standard
    var registered: [String: Any] = Key.onByDefault.reduce(into: [:]) { $0[$1.rawValue] = true }
    // Upstream's default velocity. Zero would mean a gesture that never moves.
    registered[Key.spaceGestureSpeed.rawValue] = 2000.0
    // Upstream's middle duration. Zero would mean an overlay that never shows.
    registered[Key.osdDurationMs.rawValue] = 500
    defaults.register(defaults: registered)

    storage = Snapshot(
      isEnabled: defaults.bool(forKey: Key.isEnabled.rawValue),
      f2Renames: defaults.bool(forKey: Key.f2Renames.rawValue),
      returnOpens: defaults.bool(forKey: Key.returnOpens.rawValue),
      backspaceGoesUp: defaults.bool(forKey: Key.backspaceGoesUp.rawValue),
      fileDialogKeys: defaults.bool(forKey: Key.fileDialogKeys.rawValue),
      showMenuBarIcon: defaults.bool(forKey: Key.showMenuBarIcon.rawValue),
      hyperEnabled: defaults.bool(forKey: Key.hyperEnabled.rawValue),
      instantSpaceSwitch: defaults.bool(forKey: Key.instantSpaceSwitch.rawValue),
      spaceGestureSpeed: defaults.double(forKey: Key.spaceGestureSpeed.rawValue),
      exposeDetection: defaults.bool(forKey: Key.exposeDetection.rawValue),
      spaceHotkeysEnabled: defaults.bool(forKey: Key.spaceHotkeysEnabled.rawValue),
      spaceHotkeys: Self.decodeHotkeys(defaults.data(forKey: Key.spaceHotkeys.rawValue)),
      swipeOverride: defaults.bool(forKey: Key.swipeOverride.rawValue),
      showOSD: defaults.bool(forKey: Key.showOSD.rawValue),
      osdDurationMs: defaults.integer(forKey: Key.osdDurationMs.rawValue),
      osdInMissionControl: defaults.bool(forKey: Key.osdInMissionControl.rawValue),
      osdOnHyperJump: defaults.bool(forKey: Key.osdOnHyperJump.rawValue),
      hyperBindings: Self.decodeBindings(defaults.data(forKey: Key.hyperBindings.rawValue)),
      keyboardsExcludedFromRemap:
        defaults.stringArray(forKey: Key.keyboardsExcludedFromRemap.rawValue) ?? [])
  }

  var snapshot: Snapshot {
    lock.withLock { storage }
  }

  func update(_ mutate: (inout Snapshot) -> Void) {
    let updated: Snapshot = lock.withLock {
      mutate(&storage)
      return storage
    }

    let defaults = UserDefaults.standard
    defaults.set(updated.isEnabled, forKey: Key.isEnabled.rawValue)
    defaults.set(updated.f2Renames, forKey: Key.f2Renames.rawValue)
    defaults.set(updated.returnOpens, forKey: Key.returnOpens.rawValue)
    defaults.set(updated.backspaceGoesUp, forKey: Key.backspaceGoesUp.rawValue)
    defaults.set(updated.fileDialogKeys, forKey: Key.fileDialogKeys.rawValue)
    defaults.set(updated.showMenuBarIcon, forKey: Key.showMenuBarIcon.rawValue)
    defaults.set(updated.hyperEnabled, forKey: Key.hyperEnabled.rawValue)
    defaults.set(updated.instantSpaceSwitch, forKey: Key.instantSpaceSwitch.rawValue)
    defaults.set(updated.spaceGestureSpeed, forKey: Key.spaceGestureSpeed.rawValue)
    defaults.set(updated.exposeDetection, forKey: Key.exposeDetection.rawValue)
    defaults.set(updated.spaceHotkeysEnabled, forKey: Key.spaceHotkeysEnabled.rawValue)
    defaults.set(try? JSONEncoder().encode(updated.spaceHotkeys), forKey: Key.spaceHotkeys.rawValue)
    defaults.set(updated.swipeOverride, forKey: Key.swipeOverride.rawValue)
    defaults.set(updated.showOSD, forKey: Key.showOSD.rawValue)
    defaults.set(updated.osdDurationMs, forKey: Key.osdDurationMs.rawValue)
    defaults.set(updated.osdInMissionControl, forKey: Key.osdInMissionControl.rawValue)
    defaults.set(updated.osdOnHyperJump, forKey: Key.osdOnHyperJump.rawValue)
    defaults.set(try? JSONEncoder().encode(updated.hyperBindings), forKey: Key.hyperBindings.rawValue)
    defaults.set(updated.keyboardsExcludedFromRemap, forKey: Key.keyboardsExcludedFromRemap.rawValue)

    // Both surfaces mirror these switches, so a change made in one has to reach the other.
    DispatchQueue.main.async {
      NotificationCenter.default.post(name: .settingsDidChange, object: nil)
    }
  }

  /// Nothing stored yet means a first run, which gets the stock shortcuts. Something stored
  /// but unreadable is taken at face value as "no shortcuts": silently re-binding keys the
  /// user may have deliberately cleared would be worse than binding none.
  private static func decodeHotkeys(_ data: Data?) -> [String: SpaceHotkey] {
    guard let data else {
      return SpaceAction.allCases.reduce(into: [:]) { result, action in
        result[action.rawValue] = action.defaultHotkey
      }
    }
    return (try? JSONDecoder().decode([String: SpaceHotkey].self, from: data)) ?? [:]
  }

  /// Unreadable stored bindings are treated as none at all. Refusing to launch is a better
  /// failure than launching something the user did not ask for.
  private static func decodeBindings(_ data: Data?) -> [HyperBinding] {
    guard let data, let decoded = try? JSONDecoder().decode([HyperBinding].self, from: data)
    else { return [] }
    return decoded
  }
}
