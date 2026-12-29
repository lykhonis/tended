extension Facts {
  /// Every session with an observation, in the order in which they were first seen.
  public static func sessions(observations: [Observation]) -> [SessionInfo] {
    var known: [String: KnownSession] = [:]
    for observation in observations {
      guard let id = observation.sessionID else { continue }
      known[id, default: KnownSession()].see(at: observation.at)
    }
    for observation in observations.filter({ $0.data.kind == .sessionSeen }).inOrder() {
      guard let id = observation.sessionID, case .sessionSeen(let facts) = observation.data else { continue }
      known[id]?.read(facts, at: observation.at)
    }
    let parents = known.compactMapValues(\.parentID)
    return known.map { id, session in
      SessionInfo(
        id: id, parentID: session.parentID, topLevelID: topLevel(of: id, parents: parents), title: session.title,
        firstSeenAt: session.firstSeenAt, folders: session.folders)
    }
    .sorted { ($0.firstSeenAt, $0.id) < ($1.firstSeenAt, $1.id) }
  }

  /// Parents in a circle, which only damaged data has, share the lowest identifier among them.
  private static func topLevel(of id: String, parents: [String: String]) -> String {
    var line = [id]
    var next = parents[id]
    while let parent = next {
      if let start = line.firstIndex(of: parent) { return line[start...].min() ?? parent }
      line.append(parent)
      next = parents[parent]
    }
    return line[line.count - 1]
  }
}

private struct KnownSession {
  private(set) var firstSeenAt = Int64.max
  private(set) var parentID: String?
  private(set) var title: String?
  private(set) var folders: [FolderChange] = []

  mutating func see(at moment: Int64) {
    firstSeenAt = min(firstSeenAt, moment)
  }

  /// Takes the rows in their order: the latest title counts, and the first parent, because it never changes.
  mutating func read(_ facts: SessionFacts, at moment: Int64) {
    if let createdAt = facts.createdAt { see(at: createdAt) }
    parentID = parentID ?? facts.parentID
    title = facts.title ?? title
    if let directory = facts.directory {
      folders.append(FolderChange(at: moment, directory: directory))
    }
  }
}
