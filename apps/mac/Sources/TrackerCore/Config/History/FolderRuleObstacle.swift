/// Why no rule for a folder may be added for a client.
public enum FolderRuleObstacle: Sendable, Equatable {
  /// The client or the project is archived or gone.
  case noSuchTarget
  case shared
  case ignored
  /// A folder has one rule at most.
  case hasRule
  /// The rule of a folder above it gives the same client and project.
  case decidesTheSame
}

extension ConfigHistory {
  /// nil when a rule may be added. The rules in force on the day count, and those of `current`, on which the new version
  /// is built, also when they apply from another day.
  public func obstacle(
    toRuleFor folder: String, clientID: String, projectID: String?, on day: LocalDay
  ) -> FolderRuleObstacle? {
    guard current.hasActive(clientID: clientID, projectID: projectID) else { return .noSuchTarget }
    let ofCurrent = ConfigHistory(versions: []).adding(current, appliesFrom: day).rule(folder: folder, on: day)
    return [rule(folder: folder, on: day), ofCurrent].lazy.compactMap(\.self)
      .compactMap { $0.obstacle(toRuleFor: folder, target: .client(clientID: clientID, projectID: projectID)) }.first
  }
}

extension FolderRule {
  fileprivate func obstacle(toRuleFor folder: String, target: Target) -> FolderRuleObstacle? {
    switch self.target {
    case .unassigned: .shared
    case .ignored: .ignored
    case .client where FolderPath.comparedNames(of: path) == FolderPath.comparedNames(of: folder): .hasRule
    case .client: self.target == target ? .decidesTheSame : nil
    }
  }
}

extension ConfigDocument {
  fileprivate func hasActive(clientID: String, projectID: String?) -> Bool {
    guard let client = clients.first(where: { $0.id == clientID && !$0.archived }) else { return false }
    return projectID.map { id in client.projects.contains { $0.id == id && !$0.archived } } ?? true
  }
}
