import AppKit
import SpaceKit

/// The brief overlay naming the space you just landed on.
///
/// A switch with no animation leaves nothing to tell you it happened, which on a machine with
/// several near-identical spaces is genuinely disorienting. This is what the animation used
/// to say.
@MainActor
final class SpaceOSD {
  static let shared = SpaceOSD()

  private var panel: NSPanel?
  private var hideWork: DispatchWorkItem?
  private let label = NSTextField(labelWithString: "")

  private init() {}

  func show(spaceIndex: UInt32) {
    let settings = Settings.shared.snapshot
    guard settings.showOSD else { return }
    // Mission Control paints over everything; an overlay on top of it is either invisible or
    // in the way, so it is opt-in separately.
    if iss_is_mission_control_active(), !settings.osdInMissionControl { return }

    let panel = panel ?? makePanel()
    label.stringValue = "\(spaceIndex + 1)"
    position(panel)

    hideWork?.cancel()
    panel.alphaValue = 1
    panel.orderFrontRegardless()

    let work = DispatchWorkItem { [weak self] in self?.hide() }
    hideWork = work
    DispatchQueue.main.asyncAfter(
      deadline: .now() + .milliseconds(settings.osdDurationMs), execute: work)
  }

  private func hide() {
    guard let panel else { return }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.15
      panel.animator().alphaValue = 0
    } completionHandler: {
      panel.orderOut(nil)
    }
  }

  private func makePanel() -> NSPanel {
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 140, height: 140),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false)
    panel.isFloatingPanel = true
    panel.level = .screenSaver
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    // Follows you across spaces instead of belonging to the one it was made on -- it exists
    // precisely to be seen after a switch.
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

    let backdrop = NSVisualEffectView()
    backdrop.material = .hudWindow
    backdrop.blendingMode = .behindWindow
    backdrop.state = .active
    backdrop.wantsLayer = true
    backdrop.layer?.cornerRadius = 18
    backdrop.layer?.masksToBounds = true
    backdrop.translatesAutoresizingMaskIntoConstraints = false

    label.font = .systemFont(ofSize: 64, weight: .medium)
    label.alignment = .center
    label.textColor = .labelColor
    label.translatesAutoresizingMaskIntoConstraints = false

    let content = NSView()
    content.addSubview(backdrop)
    backdrop.addSubview(label)
    NSLayoutConstraint.activate([
      backdrop.leadingAnchor.constraint(equalTo: content.leadingAnchor),
      backdrop.trailingAnchor.constraint(equalTo: content.trailingAnchor),
      backdrop.topAnchor.constraint(equalTo: content.topAnchor),
      backdrop.bottomAnchor.constraint(equalTo: content.bottomAnchor),
      label.centerXAnchor.constraint(equalTo: backdrop.centerXAnchor),
      label.centerYAnchor.constraint(equalTo: backdrop.centerYAnchor)
    ])
    panel.contentView = content

    self.panel = panel
    return panel
  }

  /// Centred on the screen holding the cursor, which is the one the switch acted on.
  private func position(_ panel: NSPanel) {
    let location = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { NSMouseInRect(location, $0.frame, false) } ?? NSScreen.main
    guard let frame = screen?.frame else { return }
    panel.setFrameOrigin(NSPoint(
      x: frame.midX - panel.frame.width / 2,
      y: frame.midY - panel.frame.height / 2))
  }
}
