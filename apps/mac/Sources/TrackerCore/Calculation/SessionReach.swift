extension Calculation {
  /// The whole local days whose lines a correction with this session and no time range can change: from the start of
  /// the local day of the earliest observation of the session's family to the end of the later of the local days of
  /// `input.now` and of the family's latest observation. nil when the input holds no observation of the family.
  public static func reach(ofSession sessionID: String, in input: CalculationInput) -> TimeRange? {
    let observations = Facts.effective(observations: input.observations, imports: input.imports)
    let sessions = Facts.sessions(observations: observations)
    guard let topLevelID = sessions.first(where: { $0.id == sessionID })?.topLevelID else { return nil }
    let family = Set(sessions.filter { $0.topLevelID == topLevelID }.map(\.id))
    let moments = observations.filter({ $0.sessionID.map(family.contains) == true }).map(\.at)
    guard let earliest = moments.min(), let latest = moments.max() else { return nil }
    let zones = Facts.zones(observations: observations)
    let lastDay = max(zones.day(at: input.now), zones.day(at: latest))
    guard let start = zones.range(of: zones.day(at: earliest)).first?.start,
      let end = zones.range(of: lastDay).last?.end
    else {
      preconditionFailure("A moment always lies in a range of its own local day")
    }
    return TimeRange(start: start, end: end)
  }
}
