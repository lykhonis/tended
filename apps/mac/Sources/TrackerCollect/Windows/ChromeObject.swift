import Foundation

package enum ChromeObject: Sendable, Equatable {
  package enum Property: String, Sendable {
    case id = "ID  "
    case mode
    case activeTab = "acTa"
    case address = "URL "
    case isLoading = "ldng"
    case title = "pnam"
  }

  case frontWindow
  case window(id: String)
  case activeTab(window: String)
  case tab(id: String, window: String)
}

enum ChromeClass: String {
  case window = "cwin"
  case tab = "CrTb"
}

extension String {
  var fourCharacterCode: FourCharCode { utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
}

extension ChromeObject {
  var specifier: NSAppleEventDescriptor? {
    switch self {
    case .frontWindow:
      Self.specifier(.window, "indx", NSAppleEventDescriptor(int32: 1), of: .null())
    case .window(let id):
      Self.specifier(.window, Property.id.rawValue, NSAppleEventDescriptor(string: id), of: .null())
    case .activeTab(let window):
      ChromeObject.window(id: window).specifier(of: .activeTab)
    case .tab(let id, let window):
      ChromeObject.window(id: window).specifier.flatMap {
        Self.specifier(.tab, Property.id.rawValue, NSAppleEventDescriptor(string: id), of: $0)
      }
    }
  }

  func specifier(of property: Property) -> NSAppleEventDescriptor? {
    specifier.flatMap {
      Self.specifier(
        "prop", "prop", NSAppleEventDescriptor(typeCode: property.rawValue.fourCharacterCode), of: $0)
    }
  }

  static func endOfTabs(ofWindow id: String) -> NSAppleEventDescriptor? {
    var all = "all ".fourCharacterCode
    guard let window = ChromeObject.window(id: id).specifier,
      let every = NSAppleEventDescriptor(
        descriptorType: "abso".fourCharacterCode, bytes: &all, length: MemoryLayout.size(ofValue: all)),
      let tabs = specifier(.tab, "indx", every, of: window)
    else { return nil }
    let place = NSAppleEventDescriptor.record()
    place.setDescriptor(tabs, forKeyword: "kobj".fourCharacterCode)
    place.setDescriptor(
      NSAppleEventDescriptor(enumCode: "end ".fourCharacterCode), forKeyword: "kpos".fourCharacterCode)
    return place.coerce(toDescriptorType: "insl".fourCharacterCode)
  }

  private static func specifier(
    _ wanted: ChromeClass, _ form: String, _ selection: NSAppleEventDescriptor, of container: NSAppleEventDescriptor
  ) -> NSAppleEventDescriptor? {
    specifier(wanted.rawValue, form, selection, of: container)
  }

  private static func specifier(
    _ wanted: String, _ form: String, _ selection: NSAppleEventDescriptor, of container: NSAppleEventDescriptor
  ) -> NSAppleEventDescriptor? {
    let object = NSAppleEventDescriptor.record()
    object.setDescriptor(
      NSAppleEventDescriptor(typeCode: wanted.fourCharacterCode), forKeyword: "want".fourCharacterCode)
    object.setDescriptor(NSAppleEventDescriptor(enumCode: form.fourCharacterCode), forKeyword: "form".fourCharacterCode)
    object.setDescriptor(selection, forKeyword: "seld".fourCharacterCode)
    object.setDescriptor(container, forKeyword: "from".fourCharacterCode)
    return object.coerce(toDescriptorType: "obj ".fourCharacterCode)
  }
}
