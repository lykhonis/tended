public enum WindowRule: Sendable, Equatable, Codable {
  case folder(path: String)
  case site(SitePattern)
  case app(bundleID: String)
  case none
}

public struct WindowDecision: Sendable, Equatable, Codable {
  public let target: Target
  public let rule: WindowRule

  public init(target: Target, rule: WindowRule) {
    self.target = target
    self.rule = rule
  }
}
