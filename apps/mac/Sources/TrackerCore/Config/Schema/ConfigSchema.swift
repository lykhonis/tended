import Foundation

extension Config {
  /// The JSON Schema of the configuration file, for editors and agents. It has the keys, types and ranges of the
  /// fields; only the reader knows the rules between values, and that a text or an amount may stand without quotes.
  /// Always the same bytes.
  public static func jsonSchema() -> Data {
    let schema = ConfigFields.file.schema.merging(["$schema": .text("http://json-schema.org/draft-07/schema#")]) { $1 }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    do {
      return try encoder.encode(JSONValue.object(schema))
    } catch {
      preconditionFailure("The JSON Schema could not be encoded: \(error)")
    }
  }
}

extension ConfigType {
  fileprivate var schema: [String: JSONValue] {
    var schema = shape
    schema["pattern"] = pattern.map(JSONValue.text)
    return schema
  }

  private var shape: [String: JSONValue] {
    switch self {
    case .integer(let range):
      ["type": .text("integer"), "minimum": .integer(range.lowerBound), "maximum": .integer(range.upperBound)]
    case .boolean: ["type": .text("boolean")]
    case .choice(let choices): ["type": .text("string"), "enum": .list(choices.map(JSONValue.text))]
    // Without quotes, an editor sees a number.
    case .amount: ["type": .list([.text("string"), .text("number")]), "minimum": .integer(0)]
    case .currency: ["type": .text("string")]
    case .path(let maximumLength), .host(let maximumLength), .sitePath(let maximumLength), .bundle(let maximumLength):
      ["type": .text("string"), "maxLength": .integer(maximumLength)]
    case .text(let length, _), .line(let length):
      ["type": .text("string"), "minLength": .integer(length.lowerBound), "maxLength": .integer(length.upperBound)]
    case .list(let item): ["type": .text("array"), "items": .object(item.schema)]
    case .map(let keys): Self.shape(of: keys)
    }
  }

  private static func shape(of keys: [ConfigKey]) -> [String: JSONValue] {
    let properties = Dictionary(keys.map { ($0.name, JSONValue.object($0.schema)) }, uniquingKeysWith: { $1 })
    let required = keys.filter(\.isRequired).map { JSONValue.text($0.name) }
    let shape: [String: JSONValue] = [
      "type": .text("object"), "properties": .object(properties), "additionalProperties": .boolean(false),
    ]
    return required.isEmpty ? shape : shape.merging(["required": .list(required)]) { $1 }
  }

  /// A default of this type, from its text in the file.
  fileprivate func value(of text: String) -> JSONValue? {
    switch self {
    case .integer: Int(text).map(JSONValue.integer)
    case .boolean: Bool(text).map(JSONValue.boolean)
    case .choice, .amount, .currency, .text, .line, .path, .host, .sitePath, .bundle: .text(text)
    case .list, .map: nil
    }
  }
}

extension ConfigKey {
  fileprivate var schema: [String: JSONValue] {
    var schema = type.schema
    schema["default"] = defaultText.flatMap(type.value)
    return schema
  }
}
