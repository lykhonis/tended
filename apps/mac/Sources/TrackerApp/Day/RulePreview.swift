import TrackerCore

struct RulePreview: Sendable {
  enum Loaded: Sendable {
    case preview(RulePreview)
    case obstacle(FolderRuleObstacle)
  }

  private enum Read: Sendable {
    case change(ConfigDocument, ConfigVersion?, EffectComparison)
    case obstacle(FolderRuleObstacle)
  }

  let document: ConfigDocument
  let inForce: ConfigVersion?
  let effect: AssignEffect.Effect

  @concurrent static func load(
    _ rule: RuleOfferModel.Rule, from day: LocalDay, until today: LocalDay, zones: ZoneHistory, now: Int64,
    calculation: any CalculationLoading, snapshots: any SnapshotStoring
  ) async throws -> Loaded {
    let read = try await Blocking.run { () throws -> Read in
      let range = zones.range(from: day, to: today) ?? TimeRange(start: now, end: now)
      let input = try calculation.calculationInput(range: range, now: now, config: nil)
      if let obstacle = input.config.obstacle(to: rule, on: today) { return .obstacle(obstacle) }
      let document = input.config.current.adding(rule)
      let after = input.replacing(config: input.config.adding(document, appliesFrom: day))
      return .change(document, input.config.inForce, EffectComparison(before: input, after: after))
    }
    switch read {
    case .obstacle(let obstacle): return .obstacle(obstacle)
    case .change(let document, let inForce, let comparison):
      let effect = try await comparison.effect(savedIn: snapshots)
      return .preview(RulePreview(document: document, inForce: inForce, effect: effect))
    }
  }
}

extension ConfigHistory {
  func obstacle(to rule: RuleOfferModel.Rule, on day: LocalDay) -> FolderRuleObstacle? {
    obstacle(toRuleFor: rule.folder, clientID: rule.target.clientID, projectID: rule.target.projectID, on: day)
  }
}

extension ConfigDocument {
  fileprivate func adding(_ rule: RuleOfferModel.Rule) -> ConfigDocument {
    let folder = ConfigFolder(path: rule.folder, projectID: rule.target.projectID)
    return replacing(
      clients: clients.map { $0.id == rule.target.clientID ? $0.replacing(folders: $0.folders + [folder]) : $0 })
  }
}
