extension TurnTarget {
  /// The turns that a prompt started in the range, up to `now`.
  static func prompted(
    in range: TimeRange, now: Int64, observations: [Observation], sessions: [SessionInfo], targets: TargetMap
  ) -> [TurnTarget] {
    let topLevelIDs = Set(sessions.map(\.topLevelID))
    return observations.compactMap { observation in
      guard observation.data.kind == .promptSent, range.contains(observation.at), observation.at <= now,
        let sessionID = observation.sessionID, topLevelIDs.contains(sessionID)
      else { return nil }
      return TurnTarget(
        sessionID: sessionID, target: targets.decision(sessionID: sessionID, at: observation.at).target)
    }
  }
}
