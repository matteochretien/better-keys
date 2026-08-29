import AppKit

/// Tracks whether Finder is frontmost. NSWorkspace wants to be consulted on the main thread,
/// so the answer is cached here for the tap thread to read on every keystroke.
final class FinderWatcher {
  static let shared = FinderWatcher()

  private let lock = NSLock()
  private var storedPID: pid_t = 0
  private var observers: [NSObjectProtocol] = []

  private init() {}

  /// Finder's process id while it is frontmost, otherwise 0.
  var frontmostFinderPID: pid_t {
    lock.withLock { storedPID }
  }

  func start() {
    update(with: NSWorkspace.shared.frontmostApplication)

    let center = NSWorkspace.shared.notificationCenter
    observers.append(
      center.addObserver(
        forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
      ) { [weak self] note in
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        self?.update(with: app)
      })

    // Finder relaunching while frontmost would otherwise leave a stale pid behind.
    observers.append(
      center.addObserver(
        forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
      ) { [weak self] note in
        guard let self,
          let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
          app.processIdentifier == self.frontmostFinderPID
        else { return }
        self.lock.withLock { self.storedPID = 0 }
      })
  }

  private func update(with app: NSRunningApplication?) {
    let pid: pid_t
    if let app, app.bundleIdentifier == Constants.finderBundleID {
      pid = app.processIdentifier
    } else {
      pid = 0
    }
    lock.withLock { storedPID = pid }
  }
}
