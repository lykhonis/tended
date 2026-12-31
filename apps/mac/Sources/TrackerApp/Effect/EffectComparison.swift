import TrackerCore

struct EffectComparison: Sendable {
  private let differences: [LineDifference]
  private let unassignedBefore: UnassignedTime
  private let unassignedAfter: UnassignedTime
  private let names: ConfigDocument

  init(before: CalculationInput, after: CalculationInput) {
    let results = (before: Calculation.run(before), after: Calculation.run(after))
    differences = Billing.differences(before: results.before.lines, after: results.after.lines)
    unassignedBefore = .total(results.before.unassigned)
    unassignedAfter = .total(results.after.unassigned)
    names = after.config.current
  }

  func effect(savedIn snapshots: any SnapshotStoring) async throws -> AssignEffect.Effect {
    let saved = try await SavedDays.load(for: differences.compactMap(\.line), from: snapshots)
    return AssignEffect.Effect(
      lines: differences.map { AssignEffect.Line($0, names: names, saved: saved) }, unassignedBefore: unassignedBefore,
      unassignedAfter: unassignedAfter)
  }
}

extension LineDifference {
  fileprivate var line: ReportLine? { after ?? before }
}

extension AssignEffect.Line {
  fileprivate init(_ difference: LineDifference, names: ConfigDocument, saved: SavedDays) {
    let client = names.clients.first { $0.id == difference.clientID }
    self.init(
      difference: difference, client: client?.name ?? difference.clientID,
      project: difference.projectID.map { id in client?.projects.first { $0.id == id }?.name ?? id },
      isInSavedReport: difference.line.map(saved.contains) ?? false)
  }
}
