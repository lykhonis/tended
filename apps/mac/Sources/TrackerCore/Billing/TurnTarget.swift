/// Whom a turn was for. A turn can have no agent run and no attention, and still say that its session worked for a client.
public struct TurnTarget: Sendable, Equatable {
  /// A top-level session.
  public let sessionID: String
  public let target: Target

  public init(sessionID: String, target: Target) {
    self.sessionID = sessionID
    self.target = target
  }
}
