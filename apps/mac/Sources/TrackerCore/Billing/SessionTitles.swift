/// The titles that a report shows for sessions.
struct SessionTitles {
  private let sessions: [String: SessionInfo]

  init(_ sessions: [SessionInfo]) {
    self.sessions = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
  }

  /// Those of the top-level sessions, because a subagent works for its session. First seen first, each once.
  func titles(of sessionIDs: [String]) -> [String] {
    let named = Set(sessionIDs.compactMap { sessions[$0]?.topLevelID })
    var known: Set<String> = []
    return named.compactMap { sessions[$0] }
      .sorted { ($0.firstSeenAt, $0.id) < ($1.firstSeenAt, $1.id) }
      .compactMap(\.title)
      .filter { known.insert($0).inserted }
  }
}
