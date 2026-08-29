import AppKit
import ApplicationServices

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
  private var statusItem: NSStatusItem?
  private var menu: NSMenu?
  private var statusHeaderItem: NSMenuItem?
  private var f2Item: NSMenuItem?
  private var returnItem: NSMenuItem?
  private var backspaceItem: NSMenuItem?
  private var fileDialogItem: NSMenuItem?
  private var hyperItem: NSMenuItem?
  private var pauseItem: NSMenuItem?
  private var permissionItem: NSMenuItem?
  private var loginItem: NSMenuItem?

  weak var delegate: AppCoordinating?

  func setup() {
    menu = createMenu()
    NotificationCenter.default.addObserver(
      forName: .settingsDidChange, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.refresh() }
    }
    refresh()
  }

  private func createMenu() -> NSMenu {
    let menu = NSMenu()
    menu.delegate = self
    menu.autoenablesItems = false

    let header = NSMenuItem(title: Constants.appName, action: nil, keyEquivalent: "")
    header.isEnabled = false
    menu.addItem(header)
    statusHeaderItem = header

    menu.addItem(NSMenuItem.separator())

    let f2 = NSMenuItem(title: "F2 renames the selection", action: #selector(toggleF2(_:)), keyEquivalent: "")
    f2.target = self
    menu.addItem(f2)
    f2Item = f2

    let returnOpens = NSMenuItem(
      title: "Return opens the selection", action: #selector(toggleReturn(_:)), keyEquivalent: "")
    returnOpens.target = self
    menu.addItem(returnOpens)
    returnItem = returnOpens

    let backspace = NSMenuItem(
      title: "Backspace goes to the enclosing folder", action: #selector(toggleBackspace(_:)), keyEquivalent: "")
    backspace.target = self
    menu.addItem(backspace)
    backspaceItem = backspace

    let fileDialog = NSMenuItem(
      title: "Backspace also goes up in Open and Save dialogs", action: #selector(toggleFileDialog(_:)), keyEquivalent: "")
    fileDialog.target = self
    menu.addItem(fileDialog)
    fileDialogItem = fileDialog

    menu.addItem(NSMenuItem.separator())

    let hyper = NSMenuItem(
      title: "Hyper key launches apps", action: #selector(toggleHyper(_:)), keyEquivalent: "")
    hyper.target = self
    menu.addItem(hyper)
    hyperItem = hyper

    menu.addItem(NSMenuItem.separator())

    let pause = NSMenuItem(title: "Pause", action: #selector(togglePause(_:)), keyEquivalent: "")
    pause.target = self
    pause.image = NSImage(systemSymbolName: "pause.circle", accessibilityDescription: nil)
    menu.addItem(pause)
    pauseItem = pause

    let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings(_:)), keyEquivalent: ",")
    settings.target = self
    settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
    menu.addItem(settings)

    let permission = NSMenuItem(
      title: "Open Accessibility Settings…", action: #selector(openAccessibilitySettings(_:)), keyEquivalent: "")
    permission.target = self
    permission.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
    menu.addItem(permission)
    permissionItem = permission

    let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin(_:)), keyEquivalent: "")
    login.target = self
    menu.addItem(login)
    loginItem = login

    menu.addItem(NSMenuItem.separator())

    let quit = NSMenuItem(
      title: "Quit \(Constants.appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    menu.addItem(quit)

    return menu
  }

  // MARK: - State

  func refresh() {
    let settings = Settings.shared.snapshot
    let trusted = AXIsProcessTrusted()
    let active = trusted && KeyTap.shared.isRunning && settings.isEnabled

    applyVisibility(settings.showMenuBarIcon)

    statusHeaderItem?.title = statusText(trusted: trusted, isEnabled: settings.isEnabled)
    f2Item?.state = settings.f2Renames ? .on : .off
    returnItem?.state = settings.returnOpens ? .on : .off
    backspaceItem?.state = settings.backspaceGoesUp ? .on : .off
    fileDialogItem?.state = settings.fileDialogKeys ? .on : .off
    hyperItem?.state = settings.hyperEnabled ? .on : .off
    pauseItem?.title = settings.isEnabled ? "Pause" : "Resume"
    pauseItem?.image = NSImage(
      systemSymbolName: settings.isEnabled ? "pause.circle" : "play.circle", accessibilityDescription: nil)
    permissionItem?.isHidden = trusted
    loginItem?.state = LaunchAtLogin.isEnabled ? .on : .off

    let symbol = active ? "square.and.pencil" : "pencil.slash"
    let image = NSImage(systemSymbolName: symbol, accessibilityDescription: Constants.appName)
    image?.isTemplate = true
    statusItem?.button?.image = image
    statusItem?.button?.appearsDisabled = !active
  }

  /// The status item is created and destroyed rather than hidden: an `NSStatusItem` kept
  /// around invisible still holds its slot in the menu bar.
  private func applyVisibility(_ visible: Bool) {
    switch (visible, statusItem) {
    case (true, nil):
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      item.menu = menu
      statusItem = item

    case (false, let item?):
      NSStatusBar.system.removeStatusItem(item)
      statusItem = nil

    default:
      break
    }
  }

  private func statusText(trusted: Bool, isEnabled: Bool) -> String {
    guard trusted else { return "Needs Accessibility permission" }
    guard KeyTap.shared.isRunning else { return "Not running" }
    guard isEnabled else { return "Paused" }
    return Settings.shared.snapshot.hyperEnabled ? "Active in Finder, Hyper on" : "Active in Finder"
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    delegate?.recheckAccessibilityPermission()
    refresh()
  }

  // MARK: - Actions

  @objc private func toggleF2(_ sender: NSMenuItem) {
    Settings.shared.update { $0.f2Renames.toggle() }
  }

  @objc private func toggleReturn(_ sender: NSMenuItem) {
    Settings.shared.update { $0.returnOpens.toggle() }
  }

  @objc private func toggleBackspace(_ sender: NSMenuItem) {
    Settings.shared.update { $0.backspaceGoesUp.toggle() }
  }

  @objc private func toggleFileDialog(_ sender: NSMenuItem) {
    Settings.shared.update { $0.fileDialogKeys.toggle() }
  }

  @objc private func toggleHyper(_ sender: NSMenuItem) {
    Settings.shared.update { $0.hyperEnabled.toggle() }
  }

  @objc private func togglePause(_ sender: NSMenuItem) {
    Settings.shared.update { $0.isEnabled.toggle() }
  }

  @objc private func openSettings(_ sender: NSMenuItem) {
    delegate?.showSettingsWindow()
  }

  @objc private func openAccessibilitySettings(_ sender: NSMenuItem) {
    guard let url = URL(string: Constants.accessibilitySettingsURL) else { return }
    NSWorkspace.shared.open(url)
  }

  @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
    LaunchAtLogin.toggle(presentingFailureFrom: nil)
    refresh()
  }
}
