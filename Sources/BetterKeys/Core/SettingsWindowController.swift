import AppKit
import ApplicationServices

/// The window that opens when the app is launched again. It carries the same switches as the
/// menu, because the menu bar icon is itself one of those switches: once it is hidden, this
/// window is the only way back in.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
  weak var delegate: AppCoordinating?

  private var window: NSWindow?
  private var statusLabel: NSTextField?
  private var permissionButton: NSButton?
  private var enableBox: NSButton?
  private var featureBoxes: [NSButton] = []
  private var f2Box: NSButton?
  private var returnBox: NSButton?
  private var backspaceBox: NSButton?
  private var fileDialogBox: NSButton?
  private var menuBarBox: NSButton?
  private var loginBox: NSButton?
  private var hyperBox: NSButton?
  private var bindingsTable: NSTableView?
  private var removeBindingButton: NSButton?
  private var addBindingButton: NSButton?
  private var hyperFootnote: NSTextField?
  private var keyboardsStack: NSStackView?
  private var instantSpaceBox: NSButton?
  private var hyperOSDBox: NSButton?
  private var speedSlider: NSSlider?
  private var exposeBox: NSButton?
  private var spaceHotkeysBox: NSButton?
  private var hotkeyFields: [String: KeyCaptureField] = [:]
  private var speedPresetPopup: NSPopUpButton?
  private var showOSDBox: NSButton?
  private var osdDurationPopup: NSPopUpButton?
  private var osdMissionControlBox: NSButton?
  private var swipeBox: NSButton?
  private var bindingSheet: HyperBindingSheet?

  /// The table's backing copy, refreshed from settings so the tap thread's snapshot is never
  /// read row by row while the user is editing.
  private var bindings: [HyperBinding] = []

  override init() {
    super.init()
    NotificationCenter.default.addObserver(
      forName: .settingsDidChange, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.refresh() }
    }
  }

  // MARK: - Presentation

  func show() {
    delegate?.recheckAccessibilityPermission()

    let window = window ?? makeWindow()
    refresh()

    // An accessory app has no Dock icon to click, so it has to ask for the foreground.
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  private func makeWindow() -> NSWindow {
    let content = makeContentView()

    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: content.fittingSize),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false)
    window.title = Constants.appName
    window.contentView = content
    window.delegate = self
    window.isReleasedWhenClosed = false
    // Leaving the window out of saved state keeps macOS from putting it back on screen when it
    // relaunches the app after a restart.
    window.isRestorable = false
    window.center()

    self.window = window
    return window
  }

  private func makeContentView() -> NSView {
    let status = NSTextField(labelWithString: "")
    status.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
    statusLabel = status

    let permission = NSButton(
      title: "Open Accessibility Settings…", target: self, action: #selector(openAccessibilitySettings))
    permission.bezelStyle = .rounded
    permissionButton = permission

    let enable = checkbox("Enable \(Constants.appName)", action: #selector(toggleEnabled))
    enableBox = enable

    let f2 = checkbox("F2 renames the selection", action: #selector(toggleF2))
    let returnOpens = checkbox("Return opens the selection", action: #selector(toggleReturn))
    let backspace = checkbox("Backspace goes to the enclosing folder", action: #selector(toggleBackspace))
    let fileDialog = checkbox("Backspace also goes up in Open and Save dialogs", action: #selector(toggleFileDialog))
    f2Box = f2
    returnBox = returnOpens
    backspaceBox = backspace
    fileDialogBox = fileDialog
    featureBoxes = [f2, returnOpens, backspace, fileDialog]

    let fileDialogNote = footnote(
      "Only Backspace carries over. Return already opens the selection in a file dialog, and "
      + "in one asking for a folder it is the only way to choose the folder you are looking "
      + "at. F2 has no rename to reach there that does not flash a menu open on the way.")

    let hyper = checkbox("Hold Caps Lock as a Hyper key", action: #selector(toggleHyper))
    hyperBox = hyper

    let table = makeBindingsTable()
    let tableScroll = NSScrollView()
    tableScroll.documentView = table
    tableScroll.hasVerticalScroller = true
    tableScroll.borderType = .bezelBorder
    tableScroll.translatesAutoresizingMaskIntoConstraints = false
    tableScroll.heightAnchor.constraint(equalToConstant: 110).isActive = true
    tableScroll.widthAnchor.constraint(equalToConstant: Constants.settingsWindowWidth - 40).isActive = true

    let add = NSButton(title: "Add…", target: self, action: #selector(addBinding))
    add.bezelStyle = .rounded
    addBindingButton = add
    let remove = NSButton(title: "Remove", target: self, action: #selector(removeBinding))
    remove.bezelStyle = .rounded
    removeBindingButton = remove
    let bindingButtons = NSStackView(views: [add, remove])
    bindingButtons.orientation = .horizontal
    bindingButtons.spacing = 8

    let instantSpace = checkbox(
      "Switch spaces instantly", action: #selector(toggleInstantSpaceSwitch))
    instantSpaceBox = instantSpace

    let hyperOSD = checkbox(
      "Show the space overlay on these shortcuts", action: #selector(toggleOSDOnHyperJump))
    hyperOSDBox = hyperOSD

    let keyboards = NSStackView()
    keyboards.orientation = .vertical
    keyboards.alignment = .leading
    keyboards.spacing = 4
    keyboardsStack = keyboards

    let hyperNote = footnote(
      "Caps Lock is remapped for the whole machine while this is on, and put back when it is "
      + "switched off or the app quits. A killed app leaves it remapped until the next launch.")
    hyperFootnote = hyperNote

    let menuBar = checkbox("Show in the menu bar", action: #selector(toggleMenuBarIcon))
    let login = checkbox("Launch at login", action: #selector(toggleLaunchAtLogin))
    menuBarBox = menuBar
    loginBox = login

    let quit = NSButton(
      title: "Quit \(Constants.appName)", target: NSApp, action: #selector(NSApplication.terminate(_:)))
    quit.bezelStyle = .rounded

    let spaceHotkeys = checkbox(
      "Move between spaces with a shortcut", action: #selector(toggleSpaceHotkeys))
    spaceHotkeysBox = spaceHotkeys

    let rows = NSStackView(views: SpaceAction.allCases.map { hotkeyRow($0) })
    rows.orientation = .vertical
    rows.alignment = .leading
    rows.spacing = 6
    rows.edgeInsets = NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
    let rowsScroll = NSScrollView()
    rowsScroll.documentView = rows
    rowsScroll.hasVerticalScroller = true
    rowsScroll.borderType = .bezelBorder
    rowsScroll.translatesAutoresizingMaskIntoConstraints = false
    rowsScroll.heightAnchor.constraint(equalToConstant: 190).isActive = true
    rowsScroll.widthAnchor.constraint(equalToConstant: Constants.settingsWindowWidth - 64).isActive = true

    let speedPopup = NSPopUpButton()
    for preset in SpacePreset.allCases { speedPopup.addItem(withTitle: preset.name) }
    speedPopup.target = self
    speedPopup.action = #selector(chooseSpeedPreset(_:))
    speedPresetPopup = speedPopup

    let speed = NSSlider(
      value: 0, minValue: 0, maxValue: 1,
      target: self, action: #selector(changeGestureSpeed(_:)))
    speed.isContinuous = false
    speed.translatesAutoresizingMaskIntoConstraints = false
    speed.widthAnchor.constraint(equalToConstant: Constants.settingsWindowWidth - 64).isActive = true
    speedSlider = speed

    let showOSD = checkbox("Show for", action: #selector(toggleShowOSD))
    showOSDBox = showOSD
    let duration = NSPopUpButton()
    for preset in Constants.osdDurations { duration.addItem(withTitle: "\(preset)ms") }
    duration.target = self
    duration.action = #selector(chooseOSDDuration(_:))
    osdDurationPopup = duration
    let osdRow = NSStackView(views: [showOSD, duration])
    osdRow.orientation = .horizontal
    osdRow.spacing = 8
    let osdMC = checkbox("Show in Mission Control", action: #selector(toggleOSDInMissionControl))
    osdMissionControlBox = osdMC

    let swipe = checkbox("Override swipe gesture", action: #selector(toggleSwipeOverride))
    swipeBox = swipe
    let expose = checkbox(
      "Detect Mission Control and Exposé (experimental)", action: #selector(toggleExposeDetection))
    exposeBox = expose

    let tabs = NSTabView()
    tabs.translatesAutoresizingMaskIntoConstraints = false
    tabs.addTabViewItem(tab("Finder", [f2, returnOpens, backspace, fileDialog, fileDialogNote]))
    tabs.addTabViewItem(tab("Hyper", [
      hyper, tableScroll, bindingButtons, instantSpace,
      footnote(
        "Without this, bringing up an app that lives on another space makes the window "
        + "server slide over to it. Arriving there first removes the slide."),
      hyperOSD,
      footnote(
        "Separate from the space shortcuts, which keep their own setting under Spaces. The "
        + "overlay has to be switched on there first."),
      sectionLabel("REMAP CAPS LOCK ON"), keyboards, hyperNote
    ]))
    tabs.addTabViewItem(tab("Spaces", [
      sectionLabel("SHORTCUTS"),
      spaceHotkeys,
      rowsScroll,
      footnote(
        "Only the two directional shortcuts start bound. The numbered ones are left empty "
        + "because macOS already spends ⌃1…⌃9 on its own space switching."),
      sectionLabel("ANIMATION SPEED"),
      speedPopup,
      speed,
      sectionLabel("ON-SCREEN DISPLAY"),
      osdRow,
      osdMC,
      sectionLabel("TRACKPAD"),
      swipe,
      expose,
      footnote(
        "Exposé detection hands a swipe back to the system while Mission Control or Exposé "
        + "is open, so you can still navigate them. It is a heuristic, hence experimental. "
        + "Hiding the display under Mission Control uses the same detection and turns it on "
        + "by itself when it needs it.")
    ]))
    tabs.addTabViewItem(tab("General", [
      enable, menuBar, login,
      footnote("With the icon hidden, open \(Constants.appName) again to bring this window back."),
      separator(), quit
    ]))

    // The status line sits above the tabs rather than inside one: permission is the reason
    // nothing works, and hiding that behind a tab makes it a puzzle.
    let header = NSStackView(views: [status, permission])
    header.orientation = .vertical
    header.alignment = .leading
    header.spacing = 8
    header.translatesAutoresizingMaskIntoConstraints = false

    let container = NSView()
    container.addSubview(header)
    container.addSubview(tabs)
    NSLayoutConstraint.activate([
      header.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
      header.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
      header.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -20),

      tabs.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 16),
      tabs.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
      tabs.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
      tabs.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
      container.widthAnchor.constraint(equalToConstant: Constants.settingsWindowWidth)
    ])
    container.frame = NSRect(origin: .zero, size: container.fittingSize)
    return container
  }

  /// One line of the shortcuts list: what it does, the key that does it, and a way to unbind.
  private func hotkeyRow(_ action: SpaceAction) -> NSView {
    let label = NSTextField(labelWithString: action.displayName)
    label.translatesAutoresizingMaskIntoConstraints = false
    label.widthAnchor.constraint(equalToConstant: 130).isActive = true

    let field = KeyCaptureField(placeholder: "Not set")
    field.capturesModifiers = true
    field.translatesAutoresizingMaskIntoConstraints = false
    field.widthAnchor.constraint(equalToConstant: 150).isActive = true
    field.onCapture = { code, flags, name in
      Settings.shared.update {
        $0.spaceHotkeys[action.rawValue] =
          SpaceHotkey(keyCode: UInt16(code), flags: flags.rawValue, label: name)
      }
    }
    hotkeyFields[action.rawValue] = field

    let clear = NSButton(title: "Clear", target: self, action: #selector(clearHotkey(_:)))
    clear.bezelStyle = .rounded
    clear.controlSize = .small
    clear.identifier = NSUserInterfaceItemIdentifier(action.rawValue)

    let row = NSStackView(views: [label, field, clear])
    row.orientation = .horizontal
    row.spacing = 8
    return row
  }

  /// One tab: the same vertical stack the window used to be, boxed up under a label.
  private func tab(_ label: String, _ views: [NSView]) -> NSTabViewItem {
    let stack = NSStackView(views: views)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
    stack.translatesAutoresizingMaskIntoConstraints = false

    let content = NSView()
    content.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
      stack.topAnchor.constraint(equalTo: content.topAnchor),
      stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor)
    ])

    let item = NSTabViewItem(identifier: label)
    item.label = label
    item.view = content
    return item
  }

  // MARK: - Building blocks

  private func checkbox(_ title: String, action: Selector) -> NSButton {
    NSButton(checkboxWithTitle: title, target: self, action: action)
  }

  private func sectionLabel(_ title: String) -> NSTextField {
    let label = NSTextField(labelWithString: title)
    label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
    label.textColor = .secondaryLabelColor
    return label
  }

  private func footnote(_ text: String) -> NSTextField {
    let label = NSTextField(wrappingLabelWithString: text)
    label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    label.textColor = .secondaryLabelColor
    label.preferredMaxLayoutWidth = Constants.settingsWindowWidth - 40
    return label
  }

  private func separator() -> NSBox {
    let box = NSBox()
    box.boxType = .separator
    box.translatesAutoresizingMaskIntoConstraints = false
    box.widthAnchor.constraint(equalToConstant: Constants.settingsWindowWidth - 40).isActive = true
    return box
  }

  private func makeBindingsTable() -> NSTableView {
    let table = NSTableView()
    table.dataSource = self
    table.delegate = self
    table.headerView = NSTableHeaderView()
    table.rowSizeStyle = .small
    table.usesAlternatingRowBackgroundColors = true
    table.allowsMultipleSelection = false

    let keyColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("key"))
    keyColumn.title = "Key"
    keyColumn.width = 70
    table.addTableColumn(keyColumn)

    let appColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("app"))
    appColumn.title = "Does"
    appColumn.width = 240
    table.addTableColumn(appColumn)

    bindingsTable = table
    return table
  }

  /// One switch per attached keyboard. A keyboard that resolves a held Caps Lock in its own
  /// firmware -- a Wooting, a QMK board -- must be left out: it never sends the hold to the
  /// Mac at all, and its short tap already arrives as a real Caps Lock that macOS handles.
  /// Remapping it would take that working tap away and give nothing back.
  private func refreshKeyboards(enabled: Bool) {
    guard let keyboards = keyboardsStack else { return }
    let excluded = Set(Settings.shared.snapshot.keyboardsExcludedFromRemap)
    let names = CapsLockRemap.shared.keyboardProductNames()

    keyboards.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for name in names {
      let box = NSButton(checkboxWithTitle: name, target: self, action: #selector(toggleKeyboard(_:)))
      box.state = excluded.contains(name) ? .off : .on
      box.isEnabled = enabled
      box.identifier = NSUserInterfaceItemIdentifier(name)
      keyboards.addArrangedSubview(box)
    }
    if names.isEmpty {
      keyboards.addArrangedSubview(footnote("No keyboard detected."))
    }
  }

  func numberOfRows(in tableView: NSTableView) -> Int { bindings.count }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    guard row < bindings.count else { return nil }
    let binding = bindings[row]
    let text = tableColumn?.identifier.rawValue == "key" ? binding.keyLabel : binding.action.summary
    let cell = NSTableCellView()
    let label = NSTextField(labelWithString: text)
    label.translatesAutoresizingMaskIntoConstraints = false
    label.lineBreakMode = .byTruncatingTail
    cell.addSubview(label)
    cell.textField = label
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
      label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
      label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
    ])
    return cell
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    removeBindingButton?.isEnabled = (bindingsTable?.selectedRow ?? -1) >= 0
  }

  // MARK: - State

  func refresh() {
    let settings = Settings.shared.snapshot
    let trusted = AXIsProcessTrusted()

    statusLabel?.stringValue = statusText(trusted: trusted, isEnabled: settings.isEnabled)
    permissionButton?.isHidden = trusted

    enableBox?.state = settings.isEnabled ? .on : .off
    f2Box?.state = settings.f2Renames ? .on : .off
    returnBox?.state = settings.returnOpens ? .on : .off
    backspaceBox?.state = settings.backspaceGoesUp ? .on : .off
    fileDialogBox?.state = settings.fileDialogKeys ? .on : .off
    menuBarBox?.state = settings.showMenuBarIcon ? .on : .off
    loginBox?.state = LaunchAtLogin.isEnabled ? .on : .off
    hyperBox?.state = settings.hyperEnabled ? .on : .off

    bindings = settings.hyperBindings
    bindingsTable?.reloadData()
    bindingsTable?.isEnabled = settings.isEnabled && settings.hyperEnabled
    addBindingButton?.isEnabled = settings.isEnabled && settings.hyperEnabled
    removeBindingButton?.isEnabled =
      settings.isEnabled && settings.hyperEnabled && (bindingsTable?.selectedRow ?? -1) >= 0
    hyperFootnote?.textColor = settings.hyperEnabled ? .secondaryLabelColor : .tertiaryLabelColor
    instantSpaceBox?.state = settings.instantSpaceSwitch ? .on : .off
    // The window server's private interface is what makes this possible; without it the
    // switch would promise something the app cannot do.
    instantSpaceBox?.isEnabled =
      settings.isEnabled && settings.hyperEnabled && SpaceLocator.isAvailable
    hyperOSDBox?.state = settings.osdOnHyperJump ? .on : .off
    // A sub-condition of the display itself. Offered while that is off, it would be a switch
    // that quietly does nothing -- so it is disabled and the footnote says where to go.
    hyperOSDBox?.isEnabled =
      settings.isEnabled && settings.hyperEnabled && settings.instantSpaceSwitch
      && settings.showOSD && SpaceLocator.isAvailable
    instantSpaceBox?.toolTip = SpaceLocator.isAvailable ? nil : "Unavailable: this build of macOS does not expose the window server calls this needs."
    refreshKeyboards(enabled: settings.isEnabled && settings.hyperEnabled)
    exposeBox?.state = settings.exposeDetection ? .on : .off
    exposeBox?.isEnabled = settings.isEnabled && SpaceLocator.isAvailable && settings.swipeOverride
    spaceHotkeysBox?.state = settings.spaceHotkeysEnabled ? .on : .off
    spaceHotkeysBox?.isEnabled = settings.isEnabled && SpaceLocator.isAvailable
    let spacesUsable = settings.isEnabled && SpaceLocator.isAvailable
    for action in SpaceAction.allCases {
      let field = hotkeyFields[action.rawValue]
      field?.setCaptured(settings.spaceHotkeys[action.rawValue]?.label ?? "")
      field?.isEnabled = spacesUsable && settings.spaceHotkeysEnabled
    }

    speedSlider?.doubleValue = SpacePreset.position(for: settings.spaceGestureSpeed)
    speedSlider?.isEnabled = spacesUsable
    // A speed set by the slider usually falls between two presets, and showing one of them
    // selected would misreport it.
    if let preset = SpacePreset.matching(settings.spaceGestureSpeed),
      let index = SpacePreset.allCases.firstIndex(of: preset) {
      speedPresetPopup?.selectItem(at: index)
    } else {
      speedPresetPopup?.select(nil)
    }
    speedPresetPopup?.isEnabled = spacesUsable

    showOSDBox?.state = settings.showOSD ? .on : .off
    showOSDBox?.isEnabled = spacesUsable
    if let index = Constants.osdDurations.firstIndex(of: settings.osdDurationMs) {
      osdDurationPopup?.selectItem(at: index)
    }
    osdDurationPopup?.isEnabled = spacesUsable && settings.showOSD
    osdMissionControlBox?.state = settings.osdInMissionControl ? .on : .off
    osdMissionControlBox?.isEnabled = spacesUsable && settings.showOSD

    swipeBox?.state = settings.swipeOverride ? .on : .off
    swipeBox?.isEnabled = spacesUsable

    // Paused means every key passes through, so the individual switches say nothing.
    for box in featureBoxes {
      box.isEnabled = settings.isEnabled
    }
    hyperBox?.isEnabled = settings.isEnabled
  }

  private func statusText(trusted: Bool, isEnabled: Bool) -> String {
    guard trusted else { return "Needs Accessibility permission" }
    guard KeyTap.shared.isRunning else { return "Not running" }
    guard isEnabled else { return "Paused" }
    return Settings.shared.snapshot.hyperEnabled ? "Active in Finder, Hyper on" : "Active in Finder"
  }

  // MARK: - Actions

  @objc private func toggleEnabled() {
    Settings.shared.update { $0.isEnabled.toggle() }
  }

  @objc private func toggleF2() {
    Settings.shared.update { $0.f2Renames.toggle() }
  }

  @objc private func toggleReturn() {
    Settings.shared.update { $0.returnOpens.toggle() }
  }

  @objc private func toggleBackspace() {
    Settings.shared.update { $0.backspaceGoesUp.toggle() }
  }

  @objc private func toggleFileDialog() {
    Settings.shared.update { $0.fileDialogKeys.toggle() }
  }

  @objc private func toggleHyper() {
    Settings.shared.update { $0.hyperEnabled.toggle() }
  }

  @objc private func clearHotkey(_ sender: NSButton) {
    guard let name = sender.identifier?.rawValue else { return }
    Settings.shared.update { $0.spaceHotkeys[name] = nil }
  }

  @objc private func chooseSpeedPreset(_ sender: NSPopUpButton) {
    let presets = SpacePreset.allCases
    guard sender.indexOfSelectedItem >= 0, sender.indexOfSelectedItem < presets.count else { return }
    Settings.shared.update { $0.spaceGestureSpeed = presets[sender.indexOfSelectedItem].value }
  }

  @objc private func chooseOSDDuration(_ sender: NSPopUpButton) {
    let durations = Constants.osdDurations
    guard sender.indexOfSelectedItem >= 0, sender.indexOfSelectedItem < durations.count else { return }
    Settings.shared.update { $0.osdDurationMs = durations[sender.indexOfSelectedItem] }
  }

  @objc private func toggleShowOSD() {
    Settings.shared.update { $0.showOSD.toggle() }
  }

  @objc private func toggleOSDInMissionControl() {
    Settings.shared.update { $0.osdInMissionControl.toggle() }
  }

  @objc private func toggleSwipeOverride() {
    Settings.shared.update { $0.swipeOverride.toggle() }
  }

  @objc private func toggleSpaceHotkeys() {
    Settings.shared.update { $0.spaceHotkeysEnabled.toggle() }
  }

  @objc private func changeGestureSpeed(_ sender: NSSlider) {
    Settings.shared.update { $0.spaceGestureSpeed = SpacePreset.speed(atPosition: sender.doubleValue) }
  }

  @objc private func toggleExposeDetection() {
    Settings.shared.update { $0.exposeDetection.toggle() }
  }

  @objc private func toggleOSDOnHyperJump() {
    Settings.shared.update { $0.osdOnHyperJump.toggle() }
  }

  @objc private func toggleInstantSpaceSwitch() {
    Settings.shared.update { $0.instantSpaceSwitch.toggle() }
  }

  @objc private func toggleKeyboard(_ sender: NSButton) {
    guard let name = sender.identifier?.rawValue else { return }
    let remap = sender.state == .on
    Settings.shared.update {
      $0.keyboardsExcludedFromRemap.removeAll { $0 == name }
      if !remap { $0.keyboardsExcludedFromRemap.append(name) }
    }
    // The exclusion only decides what `reapply` writes next; a mapping already on the device
    // has to be taken off it now.
    CapsLockRemap.shared.reapplyClearingExcluded()
  }

  @objc private func addBinding() {
    guard let window else { return }
    let sheet = HyperBindingSheet()
    bindingSheet = sheet
    sheet.present(over: window) { [weak self] binding in
      self?.bindingSheet = nil
      guard let binding else { return }
      Settings.shared.update {
        // One app per key: adding a second binding on a key replaces the first rather than
        // leaving two that can never both fire.
        $0.hyperBindings.removeAll { $0.keyCode == binding.keyCode }
        $0.hyperBindings.append(binding)
        $0.hyperBindings.sort { $0.keyLabel < $1.keyLabel }
      }
    }
  }

  @objc private func removeBinding() {
    guard let row = bindingsTable?.selectedRow, row >= 0, row < bindings.count else { return }
    let removed = bindings[row]
    Settings.shared.update { $0.hyperBindings.removeAll { $0.keyCode == removed.keyCode } }
  }

  @objc private func toggleMenuBarIcon() {
    Settings.shared.update { $0.showMenuBarIcon.toggle() }
  }

  @objc private func toggleLaunchAtLogin() {
    LaunchAtLogin.toggle(presentingFailureFrom: window)
    refresh()
  }

  @objc private func openAccessibilitySettings() {
    guard let url = URL(string: Constants.accessibilitySettingsURL) else { return }
    NSWorkspace.shared.open(url)
  }

  func windowDidBecomeKey(_ notification: Notification) {
    delegate?.recheckAccessibilityPermission()
    refresh()
  }
}
