/// The messages that show prompts and runs.
public enum PastMessageType: String, Sendable, Decodable, CaseIterable {
  case user
  /// Written by opencode, such as the result of a subagent. It can start a run.
  case synthetic
  /// The agent is done.
  case idle
}

/// A message of a session, without its text.
public struct PastMessage: Sendable, Equatable {
  public let id: String
  public let type: PastMessageType
  /// In milliseconds since 1970 in UTC.
  public let at: Int64
  public let isAutomation: Bool
}

extension PastMessage: Decodable {
  private enum CodingKeys: CodingKey { case id, type, time, metadata }
  private enum TimeKeys: CodingKey { case created }
  private enum MetadataKeys: CodingKey { case automation }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    type = try container.decode(PastMessageType.self, forKey: .type)
    at = try container.nestedContainer(keyedBy: TimeKeys.self, forKey: .time).decodeTime(forKey: .created)
    isAutomation =
      try container.contains(.metadata)
      && container.nestedContainer(keyedBy: MetadataKeys.self, forKey: .metadata).contains(.automation)
  }
}
