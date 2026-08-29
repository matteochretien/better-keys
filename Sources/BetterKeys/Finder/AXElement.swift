import ApplicationServices

/// Minimal typed wrappers over the C Accessibility API.
enum AXElement {
  /// Copies an attribute, returning the raw error alongside the value so callers can tell
  /// "this element has no such attribute" apart from "the query itself failed".
  static func copyValue(_ element: AXUIElement, _ attribute: String) -> (value: CFTypeRef?, error: AXError) {
    var value: CFTypeRef?
    let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return (value, error)
  }

  static func string(_ element: AXUIElement, _ attribute: String) -> String? {
    copyValue(element, attribute).value as? String
  }

  static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
    asElement(copyValue(element, attribute).value)
  }

  static func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
    guard let raw = copyValue(element, attribute).value as? [AnyObject] else { return [] }
    return raw.compactMap { asElement($0) }
  }

  static func attributeNames(_ element: AXUIElement) -> [String] {
    var names: CFArray?
    guard AXUIElementCopyAttributeNames(element, &names) == .success else { return [] }
    return names as? [String] ?? []
  }

  /// Whether typed text goes into this element: an inline rename field, a search field, the
  /// "Go to Folder" combo box, a "Connect to Server" address field.
  static func isTextInput(_ element: AXUIElement) -> Bool {
    if let role = string(element, kAXRoleAttribute), textRoles.contains(role) {
      return true
    }
    if let subrole = string(element, kAXSubroleAttribute), textSubroles.contains(subrole) {
      return true
    }
    // Whatever it calls itself, anything exposing a text selection range takes typed input.
    return attributeNames(element).contains(kAXSelectedTextRangeAttribute)
  }

  private static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox"]
  private static let textSubroles: Set<String> = ["AXSearchField", "AXSecureTextField"]

  /// CFTypeRef values come back as `AnyObject`; only trust ones that really are elements.
  static func asElement(_ value: CFTypeRef?) -> AXUIElement? {
    guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
  }
}
