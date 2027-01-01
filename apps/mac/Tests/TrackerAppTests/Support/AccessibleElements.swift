import AppKit

struct AccessibleElement {
  private let object: NSObject
  init(_ object: NSObject) { self.object = object }

  // The elements of SwiftUI answer these without declaring the protocol.
  private func answer(_ question: Selector) -> Any? {
    object.responds(to: question) ? object.perform(question)?.takeUnretainedValue() : nil
  }

  var label: String? { answer(#selector(NSAccessibilityProtocol.accessibilityLabel)) as? String }
  var role: String? { answer(#selector(NSAccessibilityProtocol.accessibilityRole)) as? String }
  var value: String? { answer(#selector(NSAccessibilityProtocol.accessibilityValue)) as? String }

  var frame: CGRect? { (object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue }

  var all: [AccessibleElement] {
    let children = answer(#selector(NSAccessibilityProtocol.accessibilityChildren)) as? [NSObject]
    return [self] + (children ?? []).flatMap { AccessibleElement($0).all }
  }

  func press() { _ = object.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress)) }
}

extension NSWindow {
  var accessibleElements: [AccessibleElement] { contentView.map { AccessibleElement($0).all } ?? [] }

  func element(labeled label: String) -> AccessibleElement? {
    accessibleElements.first { $0.label == label || $0.value == label }
  }
}

enum VoiceOver {
  // SwiftUI makes the elements only once something like VoiceOver asked for them.
  @MainActor static func tell(_ isOn: Bool) {
    _ = NSApplication.shared.perform(
      NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: isOn as NSNumber,
      with: "AXEnhancedUserInterface")
  }
}
