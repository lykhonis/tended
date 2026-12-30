/// A top-level session that worked for more than one client in the range of a calculation. Its title is on no line,
/// because it can tell one client what was done for another.
public struct SharedSession: Sendable, Equatable, Codable {
  public let sessionID: String
  /// The latest one stored.
  public let title: String?
  /// Those clients, ordered by identifier.
  public let clientIDs: [String]

  public init(sessionID: String, title: String?, clientIDs: [String]) {
    self.sessionID = sessionID
    self.title = title
    self.clientIDs = clientIDs
  }
}
