import ApplicationServices

/// A snapshot of what Finder's UI is actually doing right now, read from the Accessibility
/// tree rather than inferred from which keystroke happened to get us here. This is the whole
/// point of the app: a rename field opened from the File menu looks identical to one opened
/// with a shortcut, because we ask about state instead of tracking events.
struct FinderContext {
  /// Focus is inside something that takes typed text: an inline rename field, the toolbar
  /// search field, the "Go to Folder" combo box, a "Connect to Server" address field.
  let isEditingText: Bool

  /// A sheet or dialog is up, so Return belongs to its default button and Backspace to
  /// whatever field it is editing.
  let isDialogPresented: Bool

  /// True when a keystroke has to reach Finder untouched.
  var needsLiteralKeys: Bool { isEditingText || isDialogPresented }
}

extension FinderContext {
  private static let dialogRoles: Set<String> = ["AXSheet"]
  private static let dialogSubroles: Set<String> = ["AXDialog", "AXSystemDialog"]
  private static let windowRole = "AXWindow"
  private static let applicationRole = "AXApplication"

  /// Reads Finder's current context. Returns `nil` when the Accessibility API itself failed,
  /// which callers treat as "don't interfere" — a broken query should never turn into a
  /// rewritten keystroke.
  static func query(app: AXUIElement) -> FinderContext? {
    let focused = AXElement.copyValue(app, kAXFocusedUIElementAttribute)

    switch focused.error {
    case .success:
      guard let element = AXElement.asElement(focused.value) else { return nil }
      if AXElement.isTextInput(element) {
        return FinderContext(isEditingText: true, isDialogPresented: false)
      }
      return FinderContext(isEditingText: false, isDialogPresented: isInsideDialog(element))

    case .noValue, .attributeUnsupported:
      // Nothing focused at all. The Desktop with no open window reports this, and Return
      // there should still open the selection.
      return FinderContext(isEditingText: false, isDialogPresented: hasSheet(app: app))

    default:
      return nil
    }
  }

  /// Walks up from the focused element looking for an enclosing sheet.
  ///
  /// Every hop here is a synchronous round trip to Finder, and this runs inside the event
  /// tap's deadline, so the walk stops at the enclosing window: a sheet is always found
  /// below it, and nothing above it changes what Return means.
  private static func isInsideDialog(_ element: AXUIElement) -> Bool {
    var current: AXUIElement? = element
    var depth = 0

    while let node = current, depth < Constants.maxAncestorWalk {
      guard let role = AXElement.string(node, kAXRoleAttribute) else { return false }
      if dialogRoles.contains(role) { return true }
      if role == applicationRole { return false }
      if role == windowRole { return isDialogWindow(node) }

      current = AXElement.element(node, kAXParentAttribute)
      depth += 1
    }
    return false
  }

  /// Catches sheets that are up but haven't taken focus yet.
  private static func hasSheet(app: AXUIElement) -> Bool {
    guard let window = AXElement.element(app, kAXFocusedWindowAttribute) else { return false }
    return isDialogWindow(window)
  }

  /// A window is "in dialog mode" if it is one itself, or is currently hosting a sheet.
  private static func isDialogWindow(_ window: AXUIElement) -> Bool {
    if let subrole = AXElement.string(window, kAXSubroleAttribute), dialogSubroles.contains(subrole) {
      return true
    }
    return AXElement.elements(window, kAXChildrenAttribute).contains { child in
      guard let role = AXElement.string(child, kAXRoleAttribute) else { return false }
      return dialogRoles.contains(role)
    }
  }
}
