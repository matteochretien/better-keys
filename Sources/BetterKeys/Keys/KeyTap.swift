import AppKit
import SpaceKit

/// The one event tap in the app. Two unrelated sets of rules read from it: the Hyper
/// modifier, which applies everywhere, and the Finder key rewrites, which apply only once the
/// Accessibility tree confirms Finder is in a state where that is the right thing to do.
///
/// One tap rather than two on purpose. Each session tap is a separate Accessibility grant, a
/// separate chance to be torn down for running long, and the order between two of them is not
/// defined anywhere.
///
/// Runs its own thread. If the tap lived on the main run loop, anything that blocked the UI
/// would delay key delivery and eventually get the tap disabled for timing out.
final class KeyTap {
  static let shared = KeyTap()

  private var tap: CFMachPort?
  private var runLoopSource: CFRunLoopSource?
  private var tapRunLoop: CFRunLoop?
  private let eventSource = CGEventSource(stateID: .combinedSessionState)

  /// Key codes whose keyDown we consumed, so the matching keyUp goes with it. Touched only
  /// on the tap thread.
  private var swallowedKeys: Set<CGKeyCode> = []

  /// Finder's application element, rebuilt when Finder's pid changes.
  private var cachedPID: pid_t = 0
  private var cachedElement: AXUIElement?

  private(set) var isRunning = false

  /// Whether the installed tap asked for gesture events. They are only requested while the
  /// swipe override is on: subscribing to them costs a callback per event during any scroll,
  /// and there is no reason to pay that for a feature that is switched off.
  private var maskIncludesGestures = false

  private init() {}

  // MARK: - Lifecycle

  /// Installs the tap. Returns false when Accessibility permission is missing, which is the
  /// only expected reason for `tapCreate` to fail.
  @discardableResult
  func start() -> Bool {
    guard !isRunning else { return true }
    guard AXIsProcessTrusted() else { return false }

    let wantsGestures = Settings.shared.snapshot.swipeOverride
    var mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
    if wantsGestures {
      mask |= (1 << SwipeOverride.gestureEventType.rawValue)
        | (1 << SwipeOverride.dockControlEventType.rawValue)
    }
    maskIncludesGestures = wantsGestures
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap,
        place: .headInsertEventTap,
        options: .defaultTap,
        eventsOfInterest: CGEventMask(mask),
        callback: { proxy, type, event, userInfo in
          guard let userInfo else { return Unmanaged.passUnretained(event) }
          return Unmanaged<KeyTap>.fromOpaque(userInfo).takeUnretainedValue()
            .handle(proxy: proxy, type: type, event: event)
        },
        userInfo: Unmanaged.passUnretained(self).toOpaque()
      )
    else { return false }

    self.tap = tap
    swallowedKeys.removeAll()
    runOnDedicatedThread(tap: tap)
    isRunning = true
    return true
  }

  /// Puts the tap back with the right event mask when the swipe override is switched.
  ///
  /// A mask is fixed when the tap is created, so changing what we listen to means replacing
  /// the tap. Cheap, and it only happens on a settings change.
  func reconfigure() {
    guard isRunning, Settings.shared.snapshot.swipeOverride != maskIncludesGestures else { return }
    stop()
    _ = start()
  }

  func stop() {
    guard let tap else { return }

    CGEvent.tapEnable(tap: tap, enable: false)
    if let tapRunLoop {
      if let runLoopSource {
        CFRunLoopRemoveSource(tapRunLoop, runLoopSource, .commonModes)
      }
      CFRunLoopStop(tapRunLoop)
    }
    CFMachPortInvalidate(tap)

    self.tap = nil
    self.runLoopSource = nil
    self.tapRunLoop = nil
    self.cachedPID = 0
    self.cachedElement = nil
    HyperKey.shared.reset()
    SwipeOverride.shared.reset()
    isRunning = false
  }

  private func runOnDedicatedThread(tap: CFMachPort) {
    let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    runLoopSource = source

    // Wait for the thread to publish its run loop so `stop()` can never race with startup.
    let ready = DispatchSemaphore(value: 0)
    let thread = Thread { [weak self] in
      self?.tapRunLoop = CFRunLoopGetCurrent()
      CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
      CGEvent.tapEnable(tap: tap, enable: true)
      ready.signal()
      CFRunLoopRun()
    }
    thread.name = "com.matteochretien.BetterKeys.KeyTap"
    thread.qualityOfService = .userInteractive
    thread.start()
    ready.wait()
  }

  // MARK: - Event handling

  private func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
    let passthrough = Unmanaged.passUnretained(event)

    // The system disables a tap that took too long, or on certain user input. Re-arm it,
    // otherwise the app goes quietly dead until relaunch.
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let tap {
        CGEvent.tapEnable(tap: tap, enable: true)
      }
      // A Hyper hold cannot survive the tap going down: the keyUp that would have ended it
      // was never delivered, and the modifier would stay stuck on.
      HyperKey.shared.reset()
      SwipeOverride.shared.reset()
      return passthrough
    }

    // Gesture events reach us only while the override is on, since the tap does not ask for
    // them otherwise. They are handled before the keyboard path and share none of it.
    if type == SwipeOverride.gestureEventType || type == SwipeOverride.dockControlEventType {
      let settings = Settings.shared.snapshot
      guard settings.isEnabled, settings.swipeOverride else { return passthrough }
      switch SwipeOverride.shared.handle(type: type, event: event) {
      case .swallow: return nil
      case .passThrough: return passthrough
      }
    }

    guard type == .keyDown || type == .keyUp else { return passthrough }

    // Never re-examine our own injected events.
    guard event.getIntegerValueField(.eventSourceUserData) != Constants.syntheticEventMarker else {
      return passthrough
    }

    let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
    let isDown = type == .keyDown
    let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

    // Releases of keys already consumed are settled before anything reads the settings. A
    // switch flipped mid-keystroke would otherwise leak a keyUp with no keyDown behind it.
    if !isDown, swallowedKeys.remove(keyCode) != nil { return nil }

    let settings = Settings.shared.snapshot
    guard settings.isEnabled else { return passthrough }

    // Hyper goes first, and sees every key rather than only the watched ones: while it is
    // held it claims the whole keyboard, and it answers to no particular app.
    if settings.hyperEnabled {
      switch HyperKey.shared.handle(keyCode: keyCode, isDown: isDown, isRepeat: isRepeat) {
      case .swallow:
        return nil
      case .swallowAndSend(let sendKeyCode, let flags):
        inject(sendKeyCode, flags: flags, proxy: proxy)
        return nil
      case .passThrough:
        break
      }
    }

    // Space shortcuts are global like Hyper, and are checked before the Finder rules for the
    // same reason: they answer to no particular app.
    if settings.spaceHotkeysEnabled, isDown, !isRepeat {
      let flags = event.flags
      for (name, hotkey) in settings.spaceHotkeys
      where hotkey.matches(keyCode: keyCode, flags: flags) {
        guard let action = SpaceAction(rawValue: name) else { continue }
        DispatchQueue.main.async { SpaceCommands.perform(action) }
        swallowedKeys.insert(keyCode)
        return nil
      }
    }

    guard isDown, KeyCode.watched.contains(keyCode) else { return passthrough }

    // Autorepeat on a key we already rewrote: drop it rather than firing the replacement
    // over and over while the key is held down.
    if isRepeat {
      return swallowedKeys.contains(keyCode) ? nil : passthrough
    }

    guard event.flags.isDisjoint(with: KeyCode.blockingModifiers) else { return passthrough }

    let finderPID = FinderWatcher.shared.frontmostFinderPID

    // Until the dialog switch is on, nothing outside Finder is worth asking about, and this
    // is where that stays true: it is the difference between one Accessibility query for
    // keys pressed in Finder and one for every Backspace typed anywhere on the machine.
    guard finderPID != 0 || settings.fileDialogKeys else { return passthrough }

    // Being frontmost is not the same as receiving the key: a launcher panel that opens
    // without activating its app leaves Finder frontmost the whole time. It is also the only
    // way to find a file dialog, which belongs to whichever process opened it — a helper
    // process of its own, when the app that asked for it is sandboxed.
    guard let focusedPID = SystemFocus.applicationPID() else { return passthrough }

    let handled: Bool
    if focusedPID == finderPID {
      guard let context = FinderContext.query(app: finderElement(for: focusedPID)) else {
        return passthrough
      }
      handled = handleFinder(keyCode: keyCode, context: context, settings: settings, proxy: proxy)
    } else if settings.fileDialogKeys {
      guard let context = PanelContext.query(app: panelElement(for: focusedPID)) else {
        return passthrough
      }
      handled = handlePanel(keyCode: keyCode, context: context, settings: settings, proxy: proxy)
    } else {
      return passthrough
    }

    guard handled else { return passthrough }
    swallowedKeys.insert(keyCode)
    return nil
  }

  /// Returns whether the key was consumed and replaced.
  private func handleFinder(
    keyCode: CGKeyCode, context: FinderContext, settings: Settings.Snapshot, proxy: CGEventTapProxy
  ) -> Bool {
    guard !context.needsLiteralKeys else { return false }

    switch keyCode {
    case KeyCode.f2:
      // F2 is not a Finder shortcut at all, so hand it the key that is.
      guard settings.f2Renames else { return false }
      inject(KeyCode.returnKey, flags: [], proxy: proxy)

    case KeyCode.returnKey, KeyCode.keypadEnter:
      // Return means "open" everywhere except inside text and dialogs, where it still has
      // to mean "commit".
      guard settings.returnOpens else { return false }
      inject(KeyCode.letterO, flags: .maskCommand, proxy: proxy)

    case KeyCode.delete:
      // Backspace does nothing in a Finder file list, so it can take Explorer's "up one
      // level" without displacing anything. Inside text it still has to erase a character,
      // and ⌘Backspace stays Move to Trash by way of the modifier guard above.
      guard settings.backspaceGoesUp else { return false }
      // Real arrow keys carry the numeric-pad flag; the synthetic one says so too.
      inject(KeyCode.upArrow, flags: [.maskCommand, .maskNumericPad], proxy: proxy)

    default:
      return false
    }
    return true
  }

  /// Backspace inside an Open or Save dialog, which answers to ⌘↑ exactly as Finder does.
  ///
  /// It is the only one of the three keys that carries over, and the other two are missing
  /// for their own reasons.
  ///
  /// Return already opens the selection here: the dialog's default button steps into a folder
  /// on its own, and in a dialog asking for a folder rather than a file it is the only key
  /// that chooses the one you are looking at. Taking it would remove more than it added.
  ///
  /// F2 has nothing to reach. The dialog carries no menu bar and no rename shortcut, and its
  /// one rename is the `cmdRename:` item in the context menu behind a right-click. Driving
  /// that through the Accessibility API works, but `AXShowMenu` is the only way in, and the
  /// menu visibly opens over the dialog on the way past. Nothing quieter exists: the name
  /// field offers no custom actions, refuses to be made first responder, and ignores
  /// `AXConfirm`. A rename that flashes a menu open is worse than no rename.
  private func handlePanel(
    keyCode: CGKeyCode, context: PanelContext, settings: Settings.Snapshot, proxy: CGEventTapProxy
  ) -> Bool {
    guard keyCode == KeyCode.delete, settings.backspaceGoesUp, !context.needsLiteralKeys else {
      return false
    }
    inject(KeyCode.upArrow, flags: [.maskCommand, .maskNumericPad], proxy: proxy)
    return true
  }

  /// Posts a synthetic key press at this tap's position in the event stream.
  private func inject(_ keyCode: CGKeyCode, flags: CGEventFlags, proxy: CGEventTapProxy) {
    guard
      let down = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: true),
      let up = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: false)
    else { return }

    for event in [down, up] {
      event.flags = flags
      event.setIntegerValueField(.eventSourceUserData, value: Constants.syntheticEventMarker)
    }
    down.tapPostEvent(proxy)
    up.tapPostEvent(proxy)
  }

  /// Finder's AX element, carrying a short messaging timeout so a wedged query can't stall
  /// the tap past its deadline.
  private func finderElement(for pid: pid_t) -> AXUIElement {
    if pid == cachedPID, let cachedElement {
      return cachedElement
    }
    let element = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(element, Constants.axMessagingTimeout)
    cachedPID = pid
    cachedElement = element
    return element
  }

  /// The same, for whichever process is showing a file dialog. Nothing is cached: the dialog
  /// belongs to a different app each time it opens, and a sandboxed app's dialog belongs to a
  /// helper process that is replaced between launches.
  private func panelElement(for pid: pid_t) -> AXUIElement {
    let element = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(element, Constants.axMessagingTimeout)
    return element
  }
}
