import AppKit
import CoreGraphics

/// The dual role of the remapped Caps Lock key: held it is a modifier that launches apps,
/// tapped it is still Caps Lock.
///
/// Which of the two it was cannot be known at the moment the key goes down — only on the way
/// up, once we know whether anything was pressed in between. So the key press is always
/// swallowed, and the Caps Lock is replayed afterwards if it turns out nothing used it.
final class HyperKey {
  static let shared = HyperKey()

  enum Decision {
    case passThrough
    case swallow
    /// Swallow the key and put this one in its place. The tap does the sending: it owns the
    /// proxy that inserts an event at our position in the stream, and the marker that stops
    /// us from reading our own output back.
    case swallowAndSend(keyCode: CGKeyCode, flags: CGEventFlags)
  }

  /// Touched only on the tap thread.
  private var isHeld = false
  private var wasUsedAsModifier = false
  private var pressedAt: CFAbsoluteTime = 0
  /// Keys swallowed during a hold, so their keyUp goes with the keyDown. Releasing Hyper
  /// before the other key is ordinary, so this outlives the hold itself.
  private var swallowedWhileHeld: Set<CGKeyCode> = []

  private let lock = NSLock()
  private var bindings: [CGKeyCode: HyperBinding] = [:]

  private init() {
    reloadBindings()
    NotificationCenter.default.addObserver(
      forName: .settingsDidChange, object: nil, queue: nil
    ) { [weak self] _ in
      self?.reloadBindings()
    }
  }

  private func reloadBindings() {
    let indexed = Settings.shared.snapshot.hyperBindings.indexedByKeyCode()
    lock.withLock { bindings = indexed }
  }

  /// Forgets a hold in progress. The tap going down while Hyper is held would otherwise leave
  /// the modifier stuck on, swallowing every key until the next press.
  func reset() {
    isHeld = false
    wasUsedAsModifier = false
    swallowedWhileHeld.removeAll()
  }

  // MARK: - Handling

  func handle(keyCode: CGKeyCode, isDown: Bool, isRepeat: Bool) -> Decision {
    // A key released after Hyper was let go still belongs to the combination that swallowed
    // its keyDown, so this is checked before anything looks at the current hold.
    if !isDown, swallowedWhileHeld.remove(keyCode) != nil {
      return .swallow
    }

    if keyCode == KeyCode.hyper {
      return handleHyper(isDown: isDown, isRepeat: isRepeat)
    }

    guard isHeld, isDown else { return .passThrough }

    wasUsedAsModifier = true

    // Autorepeat is not a second request. Holding a combination a moment too long repeats at
    // about 30 ms, and since a shortcut aimed at the app already in front hides it, firing on
    // every repeat makes the app flicker between front and hidden -- which reads as a switch
    // that lags or refuses to take. Only a genuine first keyDown counts; the release clears
    // the key again, so pressing it twice within one hold still fires twice.
    guard !isRepeat, swallowedWhileHeld.insert(keyCode).inserted else { return .swallow }

    switch lock.withLock({ bindings[keyCode] })?.action {
    case .launch(let bundleIdentifier, _):
      AppActivator.activate(bundleIdentifier: bundleIdentifier)

    case .keystroke(let sendKeyCode, let flags, _):
      let code = CGKeyCode(sendKeyCode)
      // The modifiers the user asked for, plus the ones the key would carry on its own.
      return .swallowAndSend(
        keyCode: code,
        flags: CGEventFlags(rawValue: flags).union(KeyCode.systemFlags(for: code)))

    case nil:
      break
    }
    // Unbound keys are swallowed too. Letting them through would dump a stray letter into
    // whatever has focus every time a combination is mistyped.
    return .swallow
  }

  private func handleHyper(isDown: Bool, isRepeat: Bool) -> Decision {
    guard isDown else {
      let heldFor = CFAbsoluteTimeGetCurrent() - pressedAt
      let wasTap = !wasUsedAsModifier && heldFor < Constants.hyperTapThreshold
      isHeld = false
      wasUsedAsModifier = false

      if wasTap {
        CapsLockState.toggle()
      }
      return .swallow
    }

    // Autorepeat while held says nothing new, and the key is already ours.
    guard !isRepeat else { return .swallow }

    isHeld = true
    wasUsedAsModifier = false
    pressedAt = CFAbsoluteTimeGetCurrent()
    return .swallow
  }
}
