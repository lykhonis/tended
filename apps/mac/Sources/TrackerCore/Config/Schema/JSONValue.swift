indirect enum JSONValue: Encodable {
  case object([String: JSONValue])
  case list([JSONValue])
  case integer(Int)
  case boolean(Bool)
  case text(String)

  func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .object(let values): try container.encode(values)
    case .list(let values): try container.encode(values)
    case .integer(let value): try container.encode(value)
    case .boolean(let value): try container.encode(value)
    case .text(let value): try container.encode(value)
    }
  }
}
