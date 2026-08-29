import ApplicationServices

/// Which process keyboard input is actually going to.
///
/// `NSWorkspace.frontmostApplication` answers a different question. A Spotlight-style
/// launcher takes key focus with a non-activating panel, so no app ever "activates" and
/// Finder stays frontmost while every keystroke goes to the panel. Rewriting Return in
/// that state hands the launcher a ⌘O it has no use for, and the user gets a beep.
enum SystemFocus {
  private static let systemWide: AXUIElement = {
    let element = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(element, Constants.axMessagingTimeout)
    return element
  }()

  /// The pid holding keyboard focus, or `nil` when Accessibility could not say — which
  /// callers treat as "don't interfere", like every other failed query here.
  static func applicationPID() -> pid_t? {
    guard let app = AXElement.element(systemWide, kAXFocusedApplicationAttribute) else { return nil }
    var pid: pid_t = 0
    guard AXUIElementGetPid(app, &pid) == .success, pid != 0 else { return nil }
    return pid
  }
}
