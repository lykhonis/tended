import Foundation

/// A value made from the characters the configuration file writes for it.
protocol ConfigReadable: ConfigText {
  /// The reverse of `configText`, for characters that the type of the field allows.
  init?(configText: String)
}

extension Int: ConfigReadable {
  init?(configText: String) { self.init(configText) }
}

extension Bool: ConfigReadable {
  init?(configText: String) { self.init(configText) }
}

extension String: ConfigReadable {
  init?(configText: String) { self = configText }
}

extension Decimal: ConfigReadable {
  init?(configText: String) { self.init(string: configText) }
}

extension RoundingMode: ConfigReadable {
  init?(configText: String) { self.init(rawValue: configText) }
}

extension AgentGrouping: ConfigReadable {
  init?(configText: String) { self.init(rawValue: configText) }
}

extension Optional: ConfigReadable where Wrapped: ConfigReadable {
  init?(configText: String) {
    guard let value = Wrapped(configText: configText) else { return nil }
    self = .some(value)
  }
}
