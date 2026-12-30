/// A session as opencode has it now.
public struct PastSession: Sendable, Equatable {
  public let id: String
  /// With its directory, its project and its creation time in any case.
  public let facts: SessionFacts
  /// In milliseconds since 1970 in UTC.
  public let createdAt: Int64
  public let updatedAt: Int64
  /// Whether it began with copies of another session's messages.
  public let isFork: Bool

  /// Whether something in the range can have happened in it.
  public func isTaken(for range: TimeRange) -> Bool {
    createdAt < range.end && updatedAt >= range.start
  }
}

extension PastSession: Decodable {
  private enum CodingKeys: CodingKey { case id, projectID, parentID, title, location, time, fork }
  private enum LocationKeys: CodingKey { case directory }
  private enum TimeKeys: CodingKey { case created, updated }
  private enum ForkKeys: CodingKey { case sessionID }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let time = try container.nestedContainer(keyedBy: TimeKeys.self, forKey: .time)
    id = try container.decode(String.self, forKey: .id)
    createdAt = try time.decodeTime(forKey: .created)
    updatedAt = try time.decodeTime(forKey: .updated)
    facts = SessionFacts(
      directory: try container.nestedContainer(keyedBy: LocationKeys.self, forKey: .location)
        .decode(String.self, forKey: .directory),
      projectID: try container.decode(String.self, forKey: .projectID),
      parentID: try container.decodeWhenPresent(String.self, forKey: .parentID),
      title: try container.decodeWhenPresent(String.self, forKey: .title),
      createdAt: createdAt)
    isFork = container.contains(.fork)
    if isFork {
      _ = try container.nestedContainer(keyedBy: ForkKeys.self, forKey: .fork).decode(String.self, forKey: .sessionID)
    }
  }
}

/// An entry of opencode's list of sessions. One that cannot be read does not hide the others.
public struct ListedSession: Decodable, Sendable {
  public let id: String
  /// nil when it is not what opencode is known to give.
  public let session: PastSession?

  private enum CodingKeys: CodingKey { case id }

  public init(from decoder: any Decoder) throws {
    id = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .id)
    session = try? PastSession(from: decoder)
  }
}
