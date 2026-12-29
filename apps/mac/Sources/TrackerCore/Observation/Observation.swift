import Foundation

/// One raw fact. It is never changed after it is stored.
public struct Observation: Sendable, Equatable {
  public let id: String
  public let source: ObservationSource
  /// When it happened, in milliseconds since 1970 in UTC.
  public let at: Int64
  /// The opencode session, when the fact concerns one.
  public let sessionID: String?
  public let data: ObservationData

  public var kind: String { data.kind.rawValue }

  public init(id: String, source: ObservationSource, at: Int64, sessionID: String?, data: ObservationData) {
    self.id = id
    self.source = source
    self.at = at
    self.sessionID = sessionID
    self.data = data
  }
}

extension Observation: Codable {
  private enum CodingKeys: CodingKey {
    case id, source, kind, at, sessionID, data
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let name = try container.decode(String.self, forKey: .kind)
    guard let kind = ObservationKind(rawValue: name) else {
      throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "Unknown kind")
    }
    self.init(
      id: try container.decode(String.self, forKey: .id),
      source: try container.decode(ObservationSource.self, forKey: .source),
      at: try container.decode(Int64.self, forKey: .at),
      sessionID: try container.decodeWhenPresent(String.self, forKey: .sessionID),
      data: try container.decode(ObservationData.self, forKey: .data, configuration: kind)
    )
    try validate()
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(source, forKey: .source)
    try container.encode(kind, forKey: .kind)
    try container.encode(at, forKey: .at)
    try container.encodeIfPresent(sessionID, forKey: .sessionID)
    try container.encode(data, forKey: .data)
  }
}
