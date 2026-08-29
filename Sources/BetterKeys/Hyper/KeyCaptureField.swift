import AppKit

/// A box that listens for one keystroke and reports it.
///
/// A shortcut has to be recorded by pressing the key, not by picking its name from a list:
/// what matters is the key code the tap will see, and on a non-US layout the letter printed
/// on the cap and the code behind it do not line up the way a list would suggest.
final class KeyCaptureField: NSView {
  var onCapture: ((CGKeyCode, CGEventFlags, String) -> Void)?

  /// A trigger is pressed with Hyper already held, so its modifiers say nothing and are
  /// dropped. A keystroke being *sent* is the opposite: `⌘←` and `←` are different requests.
  var capturesModifiers = false

  /// Greys the box out and refuses focus, the way a disabled control behaves.
  var isEnabled = true {
    didSet {
      if !isEnabled, isCapturing { window?.makeFirstResponder(nil) }
      render()
    }
  }

  private let label = NSTextField(labelWithString: "")
  private let placeholder: String
  private var isCapturing = false
  private var capturedName: String?

  init(placeholder: String) {
    self.placeholder = placeholder
    super.init(frame: .zero)

    wantsLayer = true
    layer?.cornerRadius = 6
    layer?.borderWidth = 1

    label.alignment = .center
    label.translatesAutoresizingMaskIntoConstraints = false
    addSubview(label)
    NSLayoutConstraint.activate([
      label.centerXAnchor.constraint(equalTo: centerXAnchor),
      label.centerYAnchor.constraint(equalTo: centerYAnchor),
      heightAnchor.constraint(equalToConstant: 30)
    ])
    render()
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  /// Shows a shortcut that is already stored. A field standing for a saved setting has to
  /// display it, not sit empty as though nothing were bound.
  func setCaptured(_ name: String) {
    capturedName = name
    render()
  }

  override var acceptsFirstResponder: Bool { isEnabled }

  override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    window?.makeFirstResponder(self)
  }

  override func becomeFirstResponder() -> Bool {
    isCapturing = true
    render()
    return true
  }

  override func resignFirstResponder() -> Bool {
    isCapturing = false
    render()
    return true
  }

  override func keyDown(with event: NSEvent) {
    // Hyper is the modifier itself; binding it would mean it could never be released. Escape
    // is left alone so there is always a way out of the sheet.
    guard event.keyCode != KeyCode.hyper, event.keyCode != KeyCode.escape else {
      NSSound.beep()
      return
    }

    let flags = capturesModifiers ? Self.eventFlags(from: event.modifierFlags) : []
    let name = KeyName.of(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers)
    let full = KeyName.modifierSymbols(flags) + name

    capturedName = full
    render()
    onCapture?(event.keyCode, flags, full)
    window?.makeFirstResponder(nil)
  }

  /// Arrow keys and the rest of the keypad group carry the numeric-pad flag when they are
  /// pressed for real, so a synthetic one has to say so too or it reads as a different key.
  private static func eventFlags(from modifiers: NSEvent.ModifierFlags) -> CGEventFlags {
    var flags: CGEventFlags = []
    if modifiers.contains(.command) { flags.insert(.maskCommand) }
    if modifiers.contains(.control) { flags.insert(.maskControl) }
    if modifiers.contains(.option) { flags.insert(.maskAlternate) }
    if modifiers.contains(.shift) { flags.insert(.maskShift) }
    return flags
  }

  private func render() {
    if isCapturing {
      label.stringValue = "Press a key…"
      label.textColor = .secondaryLabelColor
      layer?.borderColor = NSColor.controlAccentColor.cgColor
    } else {
      let name = (capturedName?.isEmpty == false) ? capturedName : nil
      label.stringValue = name ?? placeholder
      label.textColor = isEnabled
        ? (name == nil ? .secondaryLabelColor : .labelColor)
        : .tertiaryLabelColor
      layer?.borderColor = NSColor.separatorColor.cgColor
    }
  }
}
