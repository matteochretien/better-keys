import ApplicationServices

/// A snapshot of what a file dialog — the Open and Save panels — is doing right now, read the
/// same way `FinderContext` reads Finder: by asking the Accessibility tree instead of
/// inferring it from which keystroke arrived.
///
/// The dialog is not always a window of the app in front of it. A sandboxed app gets its
/// panel from `com.apple.appkit.xpc.openAndSavePanelService`, a process of its own, so the
/// panel is found through whoever holds keyboard focus rather than whoever is frontmost.
/// `SystemFocus` already answers that question for Finder, and its answer is the right one
/// here for the same reason: the process receiving the key is the process showing the dialog.
struct PanelContext {
  /// The dialog itself, and the root of every other query against it.
  let window: AXUIElement

  /// Focus is in the Save dialog's filename field, the toolbar search field, or the text
  /// field of a sheet the dialog put up.
  let isEditingText: Bool

  /// A sheet is over the dialog — "Go to Folder", "New Folder", a replace-file warning — and
  /// owns the keys for as long as it is up.
  let isSheetPresented: Bool

  /// True when a keystroke has to reach the dialog untouched.
  var needsLiteralKeys: Bool { isEditingText || isSheetPresented }
}

extension PanelContext {
  /// AppKit's own names for the two panels. This is the one part of the dialog worth matching
  /// on: it is not translated, it does not change with the view mode, and it reads the same
  /// whether the panel is running inside the app or in the helper process a sandboxed app
  /// gets it from.
  private static let identifiers: Set<String> = ["open-panel", "save-panel"]
  private static let sheetRole = "AXSheet"

  /// Reads the dialog's context, or `nil` when the focused window is not one — which is the
  /// usual answer, since this now runs for keys pressed anywhere.
  static func query(app: AXUIElement) -> PanelContext? {
    guard let window = panelWindow(app: app) else { return nil }

    let focused = AXElement.element(app, kAXFocusedUIElementAttribute)
    return PanelContext(
      window: window,
      isEditingText: focused.map(AXElement.isTextInput) ?? false,
      isSheetPresented: hasSheet(window))
  }

  /// The focused window when the dialog stands on its own, or the sheet hanging off it when
  /// the host app presents it attached to a document window.
  private static func panelWindow(app: AXUIElement) -> AXUIElement? {
    guard let window = AXElement.element(app, kAXFocusedWindowAttribute) else { return nil }
    if isPanel(window) { return window }

    return AXElement.elements(window, kAXChildrenAttribute).first { child in
      AXElement.string(child, kAXRoleAttribute) == sheetRole && isPanel(child)
    }
  }

  private static func isPanel(_ element: AXUIElement) -> Bool {
    guard let identifier = AXElement.string(element, kAXIdentifierAttribute) else { return false }
    return identifiers.contains(identifier)
  }

  private static func hasSheet(_ window: AXUIElement) -> Bool {
    AXElement.elements(window, kAXChildrenAttribute).contains { child in
      AXElement.string(child, kAXRoleAttribute) == sheetRole
    }
  }
}
