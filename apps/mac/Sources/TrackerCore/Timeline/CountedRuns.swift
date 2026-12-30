/// The agent runs that are not of an automation, for what depends on one that is in progress.
struct CountedRuns {
  struct Stretch {
    let range: TimeRange
    let evidence: [String]
  }

  private enum Party: Hashable {
    case client(String)
    case family(String?)
  }

  /// By session, in order; pieces of a run that touch are one.
  private let bySession: [String: [(offset: Int, element: Stretch)]]
  /// Of several at once, the one that started first.
  private let byParty: [Party: Stretches<[String]>]
  private let topLevelIDs: [String: String]

  init(_ runs: [AgentRun], observations: [Observation], topLevelIDs: [String: String]) {
    let named = Set(runs.flatMap(\.evidence))
    let times = Dictionary(
      observations.filter { named.contains($0.id) }.map { ($0.id, $0.at) }, uniquingKeysWith: { max($0, $1) })
    let counted = runs.filter { !$0.automation }.sorted {
      ($0.range.start, $0.sessionID) < ($1.range.start, $1.sessionID)
    }
    // What a run names of the time after its start, such as its end, is not known yet while it goes on. Corrections
    // have no time.
    let stretches = counted.map { run in
      let evidence = run.evidence.filter { id in times[id].map { $0 <= run.range.start } ?? true }
      return (run: run, stretch: Stretch(range: run.range, evidence: evidence))
    }
    bySession = Dictionary(grouping: stretches, by: \.run.sessionID).mapValues { pieces in
      let joined = pieces.map(\.stretch).reduce(into: [Stretch]()) { joined, piece in
        if let last = joined.last, last.range.end == piece.range.start {
          let range = TimeRange(start: last.range.start, end: piece.range.end)
          joined[joined.count - 1] = Stretch(range: range, evidence: last.evidence)
        } else {
          joined.append(piece)
        }
      }
      return Array(joined.enumerated())
    }
    byParty = Dictionary(grouping: stretches) { piece in
      Self.party(piece.run.target, sessionID: piece.run.sessionID, topLevelIDs)
    }
    .mapValues { pieces in Stretches(pieces.reversed().map { ($0.stretch.range, $0.stretch.evidence) }) }
    self.topLevelIDs = topLevelIDs
  }

  var edges: [Int64] { byParty.values.flatMap(\.edges) }

  /// The evidence of a run the owner can be waiting for after that attention.
  func waitedFor(after attention: AttentionSegment, at moment: Int64) -> [String]? {
    byParty[Self.party(attention.target, sessionID: attention.sessionID, topLevelIDs)]?.value(at: moment)
  }

  func isWaitedOn(sessionID: String, target: Target, after attention: AttentionSegment) -> Bool {
    Self.party(target, sessionID: sessionID, topLevelIDs)
      == Self.party(attention.target, sessionID: attention.sessionID, topLevelIDs)
  }

  /// The run in progress in the session at the moment, or the first that starts before `latestStart`.
  func run(sessionID: String, at moment: Int64, orStartingBefore latestStart: Int64) -> Stretch? {
    let runs = bySession[sessionID] ?? []
    let before = runs.last(atOrBefore: moment) { $0.element.range.start }
    if let before, before.element.range.contains(moment) { return before.element }
    let next = runs.after(moment) { $0.range.start }.first?.element
    return next.flatMap { $0.range.start < latestStart ? $0 : nil }
  }

  private static func party(_ target: Target, sessionID: String?, _ topLevelIDs: [String: String]) -> Party {
    switch target {
    case .client(let clientID, _): .client(clientID)
    case .ignored, .unassigned: .family(sessionID.map { topLevelIDs[$0] ?? $0 })
    }
  }
}
