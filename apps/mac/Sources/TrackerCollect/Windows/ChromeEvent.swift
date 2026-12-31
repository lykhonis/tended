import Foundation

package enum ChromeEvent: Sendable, Equatable {
  package enum Value: Sendable, Equatable {
    case text(String)
    case object(ChromeObject)
  }

  package enum Name: String, Sendable, CaseIterable {
    case get = "getd"
    case set = "setd"
    case make = "crel"
    case close = "clos"
  }

  case get(ChromeObject.Property, of: ChromeObject)
  case set(ChromeObject.Property, of: ChromeObject, to: Value)
  case makeWindow(mode: String)
  case makeTab(window: String, address: String)
  case close(ChromeObject)

  package var name: Name {
    switch self {
    case .get: .get
    case .set: .set
    case .makeWindow, .makeTab: .make
    case .close: .close
    }
  }
}

extension ChromeEvent {
  func descriptor(to processID: Int32) -> NSAppleEventDescriptor? {
    guard let parameters else { return nil }
    let event = NSAppleEventDescriptor(
      eventClass: "core".fourCharacterCode, eventID: name.rawValue.fourCharacterCode,
      targetDescriptor: NSAppleEventDescriptor(processIdentifier: processID),
      returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    for (keyword, value) in parameters { event.setParam(value, forKeyword: keyword.fourCharacterCode) }
    return event
  }

  private var parameters: [String: NSAppleEventDescriptor]? {
    switch self {
    case .get(let property, let object):
      object.specifier(of: property).map { ["----": $0] }
    case .set(let property, let object, let value):
      object.specifier(of: property).flatMap { target in value.descriptor.map { ["----": target, "data": $0] } }
    case .makeWindow(let mode):
      ["kocl": Self.type(.window), "prdt": Self.record(.mode, mode)]
    case .makeTab(let window, let address):
      ChromeObject.endOfTabs(ofWindow: window).map {
        ["kocl": Self.type(.tab), "insh": $0, "prdt": Self.record(.address, address)]
      }
    case .close(let object):
      object.specifier.map { ["----": $0] }
    }
  }

  private static func type(_ type: ChromeClass) -> NSAppleEventDescriptor {
    NSAppleEventDescriptor(typeCode: type.rawValue.fourCharacterCode)
  }

  private static func record(_ property: ChromeObject.Property, _ text: String) -> NSAppleEventDescriptor {
    let record = NSAppleEventDescriptor.record()
    record.setDescriptor(NSAppleEventDescriptor(string: text), forKeyword: property.rawValue.fourCharacterCode)
    return record
  }
}

extension ChromeEvent.Value {
  fileprivate var descriptor: NSAppleEventDescriptor? {
    switch self {
    case .text(let text): NSAppleEventDescriptor(string: text)
    case .object(let object): object.specifier
    }
  }
}

package enum AppleEventFailure: Error, Sendable, Equatable {
  case notAllowed, notPermitted, noObject, late, notMade
  case reported(Int)

  init(code: Int) {
    self =
      switch code {
      case errAEEventNotPermitted, errAEEventWouldRequireUserConsent: .notPermitted
      case errAENoSuchObject, errAEIllegalIndex: .noObject
      case errAETimeout: .late
      default: .reported(code)
      }
  }
}

package enum AppleEventAnswer: Sendable, Equatable {
  case text(String)
  case flag(Bool)
  case object(id: String)
  case nothing

  static func read(_ reply: NSAppleEventDescriptor) -> Result<AppleEventAnswer, AppleEventFailure> {
    if let number = reply.paramDescriptor(forKeyword: "errn".fourCharacterCode)?.int32Value, number != 0 {
      return .failure(AppleEventFailure(code: Int(number)))
    }
    guard let result = reply.paramDescriptor(forKeyword: "----".fourCharacterCode) else { return .success(.nothing) }
    switch result.descriptorType {
    case "bool".fourCharacterCode, "true".fourCharacterCode, "fals".fourCharacterCode:
      return .success(.flag(result.booleanValue))
    case "obj ".fourCharacterCode:
      let id = result.forKeyword("seld".fourCharacterCode)?.stringValue
      return .success(id.map { .object(id: $0) } ?? .nothing)
    case "type".fourCharacterCode: return .success(.nothing)
    default: return .success(result.stringValue.map { .text($0) } ?? .nothing)
    }
  }
}
