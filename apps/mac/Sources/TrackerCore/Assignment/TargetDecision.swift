/// What decided the client of a turn.
public enum TargetSource: Sendable, Equatable, Codable {
  case correction(id: String, createdAt: Int64)
  case pin(observationID: String)
  /// The path of the rule, not the folder of the session.
  case folderRule(path: String)
  case none
}

public struct TargetDecision: Sendable, Equatable, Codable {
  public let target: Target
  /// Whether an automation started the turn.
  public let automation: Bool
  public let source: TargetSource

  public init(target: Target, automation: Bool, source: TargetSource) {
    self.target = target
    self.automation = automation
    self.source = source
  }
}
