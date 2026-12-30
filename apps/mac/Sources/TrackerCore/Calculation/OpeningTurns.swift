extension TurnTarget {
  /// The time before the first prompt of a session, where that prompt is in the range. It says whom the
  /// session worked for when a run or a response was recorded in it, or when the title may be from then. The copied
  /// prompts of a fork are not recorded, and neither is the start of a run that was under way when the recording began.
  static func opening(
    in range: TimeRange, observations: [Observation], sessions: [SessionInfo], targets: TargetMap
  ) -> [TurnTarget] {
    let topLevelIDs = Dictionary(sessions.map { ($0.id, $0.topLevelID) }, uniquingKeysWith: { $1 })
    let families = Dictionary(grouping: observations) { $0.sessionID.flatMap { topLevelIDs[$0] } }
    return sessions.compactMap { session in
      let family = families[session.id] ?? []
      let own = family.filter { $0.sessionID == session.id }
      guard let prompt = own.filter({ $0.data.kind == .promptSent }).map(\.at).min(), session.firstSeenAt < prompt,
        range.contains(prompt),
        family.contains(where: { $0.at < prompt && $0.isRunOrResponse }) || own.mayHaveTitle(at: prompt)
      else { return nil }
      return TurnTarget(
        sessionID: session.id, target: targets.decision(sessionID: session.id, at: session.firstSeenAt).target)
    }
  }
}

extension Observation {
  fileprivate var isRunOrResponse: Bool {
    switch data.kind {
    case .runStarted, .runAlive, .runEnded, .responseFinished: true
    case .promptSent, .sessionSeen, .sessionRemoved, .ownerAsked, .ownerAnswered, .resultViewed, .viewChanged,
      .viewAlive, .viewClosed, .spoolOpened, .spoolDropped, .spoolClosed, .inputMinute, .screenLocked, .screenUnlocked,
      .systemSlept, .systemWoke, .timezoneChanged, .pinStarted, .pinEnded, .pauseStarted, .pauseEnded:
      false
    }
  }
}

extension [Observation] {
  /// Whether the session of these observations had a title at the moment, as far as they can tell. A new session has
  /// none until opencode names it after its first prompt.
  fileprivate func mayHaveTitle(at moment: Int64) -> Bool {
    let seen = filter { $0.data.kind == .sessionSeen }.inOrder().compactMap { observation -> (Int64, SessionFacts)? in
      guard case .sessionSeen(let facts) = observation.data else { return nil }
      return (observation.at, facts)
    }
    guard let (named, naming) = seen.first(where: { $0.1.title != nil }) else { return false }
    // Only what gives all facts of a session, its creation among them, shows that it has no title. A title among all
    // facts can be older than they are, and a title alone is given in that moment.
    guard named > moment, let (untitled, _) = seen.last(where: { $0.1.title == nil && $0.1.createdAt != nil }) else {
      return true
    }
    return untitled < moment && naming.createdAt != nil
  }
}
