public struct Pin: Sendable, Equatable {
  public let clientID: String
  public let projectID: String?

  public init(clientID: String, projectID: String?) {
    self.clientID = clientID
    self.projectID = projectID
  }
}

extension Assignment {
  public static func pin(now: Int64, observations: [Observation], appRuns: [AppRun]) -> Pin? {
    // Running time excludes its end, so it goes one past now, or a pin of this very moment would not count.
    let coverage = Facts.coverage(appRuns: appRuns, now: now + 1)
    let pin = PinHistory(observations: observations, coverage: coverage).pin(at: now)
    guard case .client(let clientID, let projectID) = pin?.target else { return nil }
    return Pin(clientID: clientID, projectID: projectID)
  }
}
