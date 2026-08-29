import AppKit
import UniformTypeIdentifiers

/// The sheet that records one shortcut: the key that triggers it, and what it does.
@MainActor
final class HyperBindingSheet: NSObject {
  private var sheet: NSWindow?
  private var completion: ((HyperBinding?) -> Void)?

  private let modePicker = NSSegmentedControl(
    labels: ["Launch an app", "Send a key"], trackingMode: .selectOne, target: nil, action: nil)
  private let appButton = NSButton(title: "Choose Application…", target: nil, action: nil)
  private let appLabel = NSTextField(labelWithString: "No application chosen")
  private let sendCapture = KeyCaptureField(placeholder: "Click, then press the key to send")
  private let triggerCapture = KeyCaptureField(placeholder: "Click, then press a key")
  private let addButton = NSButton(title: "Add", target: nil, action: nil)

  private var chosenApp: (bundleID: String, name: String)?
  private var chosenSend: (code: CGKeyCode, flags: CGEventFlags, label: String)?
  private var chosenTrigger: (code: CGKeyCode, label: String)?

  private var isLaunchMode: Bool { modePicker.selectedSegment == 0 }

  func present(over parent: NSWindow, completion: @escaping (HyperBinding?) -> Void) {
    self.completion = completion

    let sheet = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 380, height: 260),
      styleMask: [.titled], backing: .buffered, defer: false)
    let content = makeContentView()
    sheet.contentView = content
    sheet.setContentSize(content.fittingSize)
    self.sheet = sheet

    parent.beginSheet(sheet) { _ in }
    sheet.makeFirstResponder(nil)
    refresh()
  }

  private func makeContentView() -> NSView {
    modePicker.selectedSegment = 0
    modePicker.target = self
    modePicker.action = #selector(modeChanged)

    appButton.target = self
    appButton.action = #selector(chooseApp)
    appButton.bezelStyle = .rounded

    appLabel.textColor = .secondaryLabelColor
    appLabel.lineBreakMode = .byTruncatingMiddle

    // A sent key is a request in its own right: Home and ⌘← are not the same thing.
    sendCapture.capturesModifiers = true
    sendCapture.onCapture = { [weak self] code, flags, label in
      self?.chosenSend = (code, flags, label)
      self?.refresh()
    }

    triggerCapture.onCapture = { [weak self] code, _, label in
      self?.chosenTrigger = (code, label)
      self?.refresh()
    }

    addButton.target = self
    addButton.action = #selector(confirm)
    addButton.bezelStyle = .rounded
    addButton.keyEquivalent = "\r"

    let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
    cancel.bezelStyle = .rounded

    let buttons = NSStackView(views: [NSView(), cancel, addButton])
    buttons.orientation = .horizontal
    buttons.spacing = 8
    buttons.distribution = .fill

    let note = footnote("Hyper is held together with the trigger key.")

    let stack = NSStackView(views: [
      heading("THIS SHORTCUT"),
      modePicker,
      appButton,
      appLabel,
      sendCapture,
      heading("IS TRIGGERED BY"),
      triggerCapture,
      note,
      buttons
    ])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
    stack.translatesAutoresizingMaskIntoConstraints = false

    let container = NSView()
    container.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      stack.topAnchor.constraint(equalTo: container.topAnchor),
      stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
      stack.widthAnchor.constraint(equalToConstant: 380),
      modePicker.widthAnchor.constraint(equalToConstant: 340),
      sendCapture.widthAnchor.constraint(equalToConstant: 340),
      triggerCapture.widthAnchor.constraint(equalToConstant: 340),
      buttons.widthAnchor.constraint(equalToConstant: 340)
    ])
    container.frame = NSRect(origin: .zero, size: container.fittingSize)
    return container
  }

  private func heading(_ text: String) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
    label.textColor = .secondaryLabelColor
    return label
  }

  private func footnote(_ text: String) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    label.textColor = .secondaryLabelColor
    return label
  }

  private func refresh() {
    appButton.isHidden = !isLaunchMode
    appLabel.isHidden = !isLaunchMode
    sendCapture.isHidden = isLaunchMode

    appLabel.stringValue = chosenApp?.name ?? "No application chosen"
    let hasAction = isLaunchMode ? chosenApp != nil : chosenSend != nil
    addButton.isEnabled = hasAction && chosenTrigger != nil

    sheet?.setContentSize(sheet?.contentView?.fittingSize ?? .zero)
  }

  // MARK: - Actions

  @objc private func modeChanged() {
    refresh()
  }

  @objc private func chooseApp() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.application]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.directoryURL = URL(fileURLWithPath: "/Applications")

    guard panel.runModal() == .OK, let url = panel.url else { return }
    // An app with no bundle identifier cannot be found again once it stops running, so there
    // is nothing worth storing.
    guard let identifier = Bundle(url: url)?.bundleIdentifier else {
      appLabel.stringValue = "That app has no bundle identifier"
      return
    }
    chosenApp = (
      identifier,
      FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
    refresh()
  }

  @objc private func confirm() {
    guard let trigger = chosenTrigger else { return }

    let action: HyperAction
    if isLaunchMode {
      guard let app = chosenApp else { return }
      action = .launch(bundleIdentifier: app.bundleID, appName: app.name)
    } else {
      guard let send = chosenSend else { return }
      action = .keystroke(keyCode: UInt16(send.code), flags: send.flags.rawValue, label: send.label)
    }

    finish(with: HyperBinding(
      keyCode: UInt16(trigger.code), keyLabel: trigger.label, action: action))
  }

  @objc private func cancel() {
    finish(with: nil)
  }

  private func finish(with binding: HyperBinding?) {
    guard let sheet, let parent = sheet.sheetParent else { return }
    parent.endSheet(sheet)
    sheet.orderOut(nil)
    self.sheet = nil
    completion?(binding)
    completion = nil
  }
}
