public enum CorrectionKind: String, Sendable, Codable {
  case assign, exclude
}

/// What the owner put right by hand, for a session, a time range, or a session within a time range.
public struct Correction: Sendable, Equatable, Codable {
  public let id: String
  public let kind: CorrectionKind
  public let sessionID: String?
  /// Set together with `endAt`; the start is included and the end is not.
  public let startAt: Int64?
  public let endAt: Int64?
  /// Set for every `assign`.
  public let clientID: String?
  public let projectID: String?
  public let createdAt: Int64
  /// Set when the owner took it back.
  public let revertedAt: Int64?

  public init(
    id: String, kind: CorrectionKind, sessionID: String?, startAt: Int64?, endAt: Int64?, clientID: String?,
    projectID: String?, createdAt: Int64, revertedAt: Int64?
  ) {
    self.id = id
    self.kind = kind
    self.sessionID = sessionID
    self.startAt = startAt
    self.endAt = endAt
    self.clientID = clientID
    self.projectID = projectID
    self.createdAt = createdAt
    self.revertedAt = revertedAt
  }
}
