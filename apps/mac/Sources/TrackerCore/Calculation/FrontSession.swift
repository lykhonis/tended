public struct FrontSession: Sendable, Equatable, Codable {
  public let sessionID: String
  public let title: String?
  public static let ownOpeningSeconds = 2
}

extension Calculation {
  public static func sessionInFront(_ input: CalculationInput, ownerTurnedAt moment: Int64) -> FrontSession? {
    let ownOpening = TimeRange(start: moment - Int64(FrontSession.ownOpeningSeconds) * 1000, end: moment + 1)
    let known = input.observations.filter { observation in
      observation.at <= moment && !(observation.data.isLossOfFocus && ownOpening.contains(observation.at))
    }
    let runs = upToAgentRuns(
      of: CalculationInput(
        observations: known, imports: input.imports, appRuns: input.appRuns, corrections: input.corrections,
        config: input.config, range: input.range, now: moment + 1))
    let topLevelIDs = runs.sessions.topLevelIDs
    let evidence = Timeline.front(
      past: runs.observations.inOrder(), topLevelIDs: topLevelIDs,
      runs: CountedRuns(runs.agentRuns, observations: runs.observations, topLevelIDs: topLevelIDs),
      targets: runs.targets,
      limits: AttentionLimits(settings: input.config.settings, terms: input.config.terms, zones: runs.zones))
    guard let sessionID = evidence.inFront.value(at: moment)?.sessionID else { return nil }
    let topLevelID = topLevelIDs[sessionID] ?? sessionID
    return FrontSession(sessionID: topLevelID, title: runs.sessions.first { $0.id == topLevelID }?.title)
  }
}

extension ObservationData {
  fileprivate var isLossOfFocus: Bool {
    if case .viewChanged(_, .notFocused) = self { true } else { false }
  }
}
