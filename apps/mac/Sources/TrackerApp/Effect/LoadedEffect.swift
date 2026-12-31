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
    return LoadedEffect(input: change.input, effect: try await change.comparison.effect(savedIn: snapshots))
  }
}

private struct Change {
  let input: CalculationInput
  let comparison: EffectComparison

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
    comparison = EffectComparison(before: input, after: input.adding(correction))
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
