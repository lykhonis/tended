import Foundation

/// A key with the text of its value in the part of the document that owns it.
struct ConfigField<Owner>: Sendable {
  let key: ConfigKey
  /// As the file would write it; nil when there is no value.
  let text: @Sendable (Owner) -> String?
}

/// A field that may be left out of the file, with its default.
struct ConfigSetting<Owner, Value: ConfigText>: Sendable {
  let field: ConfigField<Owner>
  let defaultValue: Value
  let value: @Sendable (Owner) -> Value

  init(
    _ name: String, _ type: ConfigType, defaultValue: Value, carriesDay: Bool = true,
    value: @escaping @Sendable (Owner) -> Value
  ) {
    let key = ConfigKey(name, type, defaultText: defaultValue.configText, carriesDay: carriesDay)
    field = ConfigField(key: key) { value($0).configText }
    self.defaultValue = defaultValue
    self.value = value
  }
}

/// A value that the configuration file writes as one scalar.
protocol ConfigText: Sendable, Equatable {
  /// nil when there is no value to write.
  var configText: String? { get }
}

extension Int: ConfigText {
  var configText: String? { String(self) }
}

extension Bool: ConfigText {
  var configText: String? { self ? "true" : "false" }
}

extension String: ConfigText {
  var configText: String? { self }
}

extension Decimal: ConfigText {
  var configText: String? { description }
}

extension RoundingMode: ConfigText {
  var configText: String? { rawValue }
}

extension AgentGrouping: ConfigText {
  var configText: String? { rawValue }
}

extension Optional: ConfigText where Wrapped: ConfigText {
  var configText: String? { flatMap(\.configText) }
}
