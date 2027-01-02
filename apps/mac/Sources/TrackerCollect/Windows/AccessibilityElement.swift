import ApplicationServices
import TrackerCore

public struct AccessibilityElement {
  static let timeout = Duration.milliseconds(250)

  let element: AXUIElement

  private init(_ element: AXUIElement) {
    AXUIElementSetMessagingTimeout(element, Float(Self.timeout / .seconds(1)))
    self.element = element
  }

  public static func app(processID: Int32) -> AccessibilityElement {
    AccessibilityElement(AXUIElementCreateApplication(processID))
  }

  public func text(_ attribute: String) throws(WindowReadFailure) -> String? {
    try value(attribute) as? String
  }

  public func child(_ attribute: String) throws(WindowReadFailure) -> AccessibilityElement? {
    try value(attribute).flatMap(Self.element)
  }

  public func children(_ attribute: String) throws(WindowReadFailure) -> [AccessibilityElement] {
    guard let values = try value(attribute) as? [CFTypeRef] else { return [] }
    return values.compactMap(Self.element)
  }

  public func isSame(as other: AccessibilityElement) -> Bool { CFEqual(element, other.element) }

  public func switchOn(_ attribute: String) -> Bool {
    AXUIElementSetAttributeValue(element, attribute as CFString, kCFBooleanTrue) == .success
  }

  public func perform(_ action: String) -> Bool {
    AXUIElementPerformAction(element, action as CFString) == .success
  }

  private func value(_ attribute: String) throws(WindowReadFailure) -> CFTypeRef? {
    var value: CFTypeRef?
    switch AXUIElementCopyAttributeValue(element, attribute as CFString, &value) {
    case .success: return value
    case .noValue, .attributeUnsupported: return nil
    case .apiDisabled: throw .noPermission
    default: throw .noAnswer
    }
  }

  private static func element(_ value: CFTypeRef) -> AccessibilityElement? {
    guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    // Swift has no checked cast to a Core Foundation type; the line above is the check.
    return AccessibilityElement(value as! AXUIElement)
  }
}
