/// Which sessions a report names, and which it must not.
struct SessionTitles {
  private let sessions: [String: SessionInfo]

  init(_ sessions: [SessionInfo]) {
    self.sessions = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
  }

  /// Those of the top-level sessions, because a subagent works for its session. First seen first, each once.
  func titles(of sessionIDs: [String], without shared: Set<String>) -> [String] {
    let named = Set(sessionIDs.compactMap { sessions[$0]?.topLevelID }).subtracting(shared)
    var known: Set<String> = []
    return named.compactMap { sessions[$0] }
      .sorted { ($0.firstSeenAt, $0.id) < ($1.firstSeenAt, $1.id) }
      .compactMap(\.title)
      .filter { known.insert($0).inserted }
  }

  /// The clock is not asked: it does not show all work, such as the runs of a pin or of a time-range correction.
  func targets(attention: [AttentionSegment], agentRuns: [AgentRun], turns: [TurnTarget]) -> [String: [Target]] {
    let uses =
      attention.compactMap { segment in segment.sessionID.map { ($0, segment.target) } }
      + agentRuns.map { ($0.sessionID, $0.target) } + turns.map { ($0.sessionID, $0.target) }
    return uses.reduce(into: [String: [Target]]()) { targets, use in
      targets[sessions[use.0]?.topLevelID ?? use.0, default: []].append(use.1)
    }
  }

  func shared(attention: [AttentionSegment], agentRuns: [AgentRun], turns: [TurnTarget]) -> [SharedSession] {
    let targetsBySession = targets(attention: attention, agentRuns: agentRuns, turns: turns)
    let clientIDs = targetsBySession.mapValues { targets -> Set<String> in
      Set(
        targets.compactMap { target -> String? in
          guard case .client(let clientID, _) = target else { return nil }
          return clientID
        })
    }
    let shared = clientIDs.filter { $0.value.count > 1 }
    // A session that is known only as a parent was first seen with the first of its subagents.
    let firstSeen = sessions.values.reduce(into: [String: Int64]()) { firstSeen, session in
      guard shared[session.topLevelID] != nil else { return }
      let known = sessions[session.topLevelID] ?? session
      firstSeen[session.topLevelID] = min(firstSeen[session.topLevelID] ?? .max, known.firstSeenAt)
    }
    return shared.keys.sorted { (firstSeen[$0] ?? .max, $0) < (firstSeen[$1] ?? .max, $1) }.map { id in
      SharedSession(sessionID: id, title: sessions[id]?.title, clientIDs: (shared[id] ?? []).sorted())
    }
  }
}
