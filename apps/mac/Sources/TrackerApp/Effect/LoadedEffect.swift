import Foundation
import TrackerCore

struct SessionNotFound: Error, LocalizedError {
  let errorDescription: String? = "No activity of the session was found."
}

struct LoadedEffect: Sendable {
  let input: CalculationInput
  let effect: AssignEffect.Effect

  @concurrent static func load(
    _ correction: Correction, in input: CalculationInput, from calculation: any CalculationLoading,
    snapshots: any SnapshotStoring
  ) async throws -> LoadedEffect {
    let change = try await Blocking.run { try Change(correction, in: input, from: calculation) }
    let saved = try await SavedDays.load(for: change.differences.compactMap(\.line), from: snapshots)
    let effect = AssignEffect.Effect(
      lines: change.differences.map { AssignEffect.Line($0, names: change.input.config.current, saved: saved) },
      unassignedBefore: change.unassignedBefore, unassignedAfter: change.unassignedAfter)
    return LoadedEffect(input: change.input, effect: effect)
  }
}

private struct Change {
  let input: CalculationInput
  let differences: [LineDifference]
  let unassignedBefore: UnassignedTime
  let unassignedAfter: UnassignedTime

  init(_ correction: Correction, in shown: CalculationInput, from calculation: any CalculationLoading) throws {
    guard let sessionID = correction.sessionID, let reach = Calculation.reach(ofSession: sessionID, in: shown) else {
      throw SessionNotFound()
    }
    let load = { try calculation.calculationInput(range: $0, now: shown.now, config: nil) }
    let loaded = try load(reach)
    // An import can have stored other days of the session since the shown input was loaded.
    if let present = Calculation.reach(ofSession: sessionID, in: loaded), present.goesBeyond(reach) {
      input = try load(present)
    } else {
      input = loaded
    }
    let before = Calculation.run(input)
    let after = Calculation.run(input.adding(correction))
    differences = Billing.differences(before: before.lines, after: after.lines)
    unassignedBefore = UnassignedTime.total(before.unassigned)
    unassignedAfter = UnassignedTime.total(after.unassigned)
  }
}

extension TimeRange {
  fileprivate func goesBeyond(_ other: TimeRange) -> Bool { start < other.start || end > other.end }
}

extension CalculationInput {
  fileprivate func adding(_ correction: Correction) -> CalculationInput {
    CalculationInput(
      observations: observations, imports: imports, appRuns: appRuns, corrections: corrections + [correction],
      config: config, range: range, now: now)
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
