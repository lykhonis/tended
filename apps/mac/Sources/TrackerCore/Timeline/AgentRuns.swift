/// One piece of a run with one client.
public struct AgentRun: Sendable, Equatable, Codable {
  public let sessionID: String
  /// Without waits for the owner and recorded sleep, within the run limit, and cut where a turn starts.
  public let range: TimeRange
  public let target: Target
  /// Whether an automation started the turn.
  public let automation: Bool
  /// The observations that gave the run its start and its end and the cuts before this piece, and then the pin or
  /// correction that decided the client.
  public let evidence: [String]

  public init(sessionID: String, range: TimeRange, target: Target, automation: Bool, evidence: [String]) {
    self.sessionID = sessionID
    self.range = range
    self.target = target
    self.automation = automation
    self.evidence = evidence
  }
}

extension [AgentRun] {
  /// By their start, and those that start together by their session.
  func inOrder() -> [AgentRun] {
    sorted { ($0.range.start, $0.sessionID) < ($1.range.start, $1.sessionID) }
  }
}

public enum Timeline {
  /// Every run of every session, in order. What is recorded after `now` has not happened yet.
  public static func agentRuns(
    observations: [Observation], sessions: [SessionInfo], targets: TargetMap, settings: SettingsHistory,
    zones: ZoneHistory, range: TimeRange, now: Int64
  ) -> [AgentRun] {
    let past = observations.filter { $0.at <= now && ($0.source == .presence || $0.concernsRun) }.inOrder()
    let bySession = Dictionary(grouping: past.filter(\.concernsRun), by: \.sessionID)
    let runs = bySession.values.map { RecordedRun.all(in: $0, now: now) }
    let sleeps = Sleeps(presence: past.filter { $0.source == .presence })
    let waits = waits(in: Array(bySession.values), runs: runs.flatMap(\.self), sessions: sessions)
    let topLevelIDs = Dictionary(sessions.map { ($0.id, $0.topLevelID) }, uniquingKeysWith: { $1 })
    // Once for each family, because sorting the turns again for every run would take most of the time.
    let turns = Dictionary(
      uniqueKeysWithValues: Set(bySession.keys.compactMap(\.self).map { topLevelIDs[$0] ?? $0 }).map { id in
        (id, Array(targets.turnBoundaries(topLevelID: id).enumerated()))
      })
    let runsWithWaits = runs.flatMap { ofSession in
      Cut.during(ofSession, waits: ofSession.first.flatMap { waits[$0.sessionID] } ?? [])
    }

    return runsWithWaits.flatMap { run, waits -> [AgentRun] in
      let cuts = (waits + sleeps.around(run.range)).filter { $0.range(in: run.range) != nil }
      // The day on which the run started decides, also after midnight, so that a run never changes its limit.
      let limit = settings.value(on: zones.day(at: run.range.start)).agentRunLimitSeconds
      let boundaries = turns[topLevelIDs[run.sessionID] ?? run.sessionID] ?? []
      return [run.range].removing(cuts.compactMap { $0.range(in: run.range) })
        .keepingFirst(milliseconds: Int64(limit) * 1000)
        .flatMap { piece in
          piece.split(at: boundaries.after(piece.start) { $0 }.prefix { $0.element < piece.end }.map(\.element))
        }
        .compactMap { piece in
          piece.intersection(range).map { visible in
            // Later cuts are not named, because they are not loaded when they start after what is asked for.
            let earlier = cuts.filter { $0.start < piece.start }
            let decision = targets.decision(sessionID: run.sessionID, at: piece.start)
            return AgentRun(
              sessionID: run.sessionID, range: visible, target: decision.target, automation: decision.automation,
              evidence: (run.evidence + earlier.flatMap(\.evidence)).identifiers + decision.source.evidence)
          }
        }
    }
    .inOrder()
  }

  static func latestRuns(observations: [Observation], now: Int64) -> [String: LatestRun] {
    let past = observations.filter { $0.at <= now && $0.concernsRun }.inOrder()
    return Dictionary(grouping: past, by: \.sessionID).values.reduce(into: [:]) { latest, history in
      guard let session = history.first?.sessionID else { return }
      guard let run = RecordedRun.all(in: history, now: now).last else {
        let asked = Cut.waits(in: history, runEnds: [:]).filter { !$0.isAnswered }.map(\.start).min()
        latest[session] = asked.map { LatestRun(startedAt: $0, state: .waiting(since: $0)) }
        return
      }
      latest[run.sessionID] = LatestRun(
        run, waits: Cut.waits(in: history, runEnds: [run.started.id: run.range.end]))
    }
  }

  /// By session, the waits that stop it: its own and those of every session below it.
  private static func waits(
    in histories: [[Observation]], runs: [RecordedRun], sessions: [SessionInfo]
  ) -> [String: [Cut]] {
    let ends = Dictionary(runs.map { ($0.started.id, $0.range.end) }, uniquingKeysWith: { $1 })
    let parents = Dictionary(
      sessions.compactMap { session in session.parentID.map { (session.id, $0) } }, uniquingKeysWith: { $1 })
    return histories.reduce(into: [:]) { stopped, history in
      let waits = Cut.waits(in: history, runEnds: ends)
      guard !waits.isEmpty, let waiting = history.first?.sessionID else { return }
      var line = [waiting]
      while let parent = parents[line[line.count - 1]], !line.contains(parent) { line.append(parent) }
      for session in line { stopped[session, default: []] += waits }
    }
  }
}

struct LatestRun {
  enum State {
    case running
    case waiting(since: Int64)
    case ended(at: Int64, outcome: RunOutcome)
  }

  let startedAt: Int64
  let state: State

  fileprivate init(startedAt: Int64, state: State) {
    self.startedAt = startedAt
    self.state = state
  }

  fileprivate init(_ run: RecordedRun, waits: [Cut]) {
    startedAt = run.range.start
    guard run.isGoingOn else {
      let outcome = if case .runEnded(let outcome) = run.last.data { outcome } else { RunOutcome.unknown }
      state = .ended(at: run.range.end, outcome: outcome)
      return
    }
    let open = waits.filter { !$0.isAnswered && run.range.start <= $0.start }.map(\.start).min()
    state = open.map { .waiting(since: $0) } ?? .running
  }
}

struct RecordedRun {
  let sessionID: String
  let started: Observation
  /// The end, or the last sign of life of a run without one.
  let last: Observation
  let range: TimeRange
  let isGoingOn: Bool

  var evidence: [Observation] { [started, last] }
  var hasEnd: Bool { last.data.kind == .runEnded }

  private init?(from started: Observation, to last: Observation, end: Int64, isGoingOn: Bool = false) {
    guard let sessionID = started.sessionID else { return nil }
    self.sessionID = sessionID
    self.started = started
    self.last = last
    range = TimeRange(start: started.at, end: end)
    self.isGoingOn = isGoingOn
  }

  static func all(in history: [Observation], now: Int64) -> [RecordedRun] {
    var runs: [RecordedRun?] = []
    var open: (started: Observation, lastSign: Observation)?
    for observation in history {
      switch (observation.data, open) {
      case (.runStarted, let run):
        if let run { runs.append(RecordedRun(from: run.started, to: run.lastSign, end: run.lastSign.at)) }
        open = (observation, observation)
      case (.runAlive, let run?):
        open = (run.started, observation)
      case (.runEnded, let run?):
        runs.append(RecordedRun(from: run.started, to: observation, end: observation.at))
        open = nil
      default:
        break
      }
    }
    if let open {
      let isAlive = SignOfLife.isFresh(open.lastSign.at, now: now)
      runs.append(
        RecordedRun(
          from: open.started, to: open.lastSign, end: isAlive ? now : open.lastSign.at, isGoingOn: isAlive))
    }
    return runs.compactMap(\.self)
  }
}

private struct Cut {
  let start: Int64
  /// nil: until the end of the run it is cut from, when that run was going on at the start.
  let end: Int64?
  let isAnswered: Bool
  let evidence: [Observation]

  init(start: Int64, end: Int64?, isAnswered: Bool = false, evidence: [Observation]) {
    self.start = start
    self.end = end
    self.isAnswered = isAnswered
    self.evidence = evidence
  }

  func range(in run: TimeRange) -> TimeRange? {
    if let end { return run.intersection(TimeRange(start: start, end: end)) }
    return run.contains(start) ? TimeRange(start: start, end: run.end) : nil
  }

  /// A wait without an answer ends with the run it was asked in; when the start of that run was not recorded, nothing
  /// tells its end.
  static func waits(in history: [Observation], runEnds: [String: Int64]) -> [Cut] {
    let edges = history.enumerated().filter { $0.element.data.kind == .runStarted || $0.element.data.kind == .runEnded }
    var answers: [Request: Observation] = [:]
    var waits: [Cut] = []
    for (index, observation) in history.enumerated().reversed() {
      guard let request = observation.request else { continue }
      guard request.isAsked else {
        answers[request] = observation
        continue
      }
      let answer = answers[request.answered]
      let edge = edges.last(atOrBefore: Int64(index)) { Int64($0.offset) }
      waits.append(
        Cut(
          start: observation.at, end: answer?.at ?? edge.flatMap { runEnds[$0.element.id] },
          isAnswered: answer != nil, evidence: [observation, answer].compactMap(\.self)))
    }
    return waits
  }

  /// Each of the runs of one session, given in order, with the waits that can cut it.
  static func during(_ runs: [RecordedRun], waits: [Cut]) -> [(run: RecordedRun, waits: [Cut])] {
    var coming = waits.sorted { $0.start < $1.start }[...]
    var open: [Cut] = []
    return runs.map { run in
      let started = coming.prefix { $0.start < run.range.end }
      coming = coming.dropFirst(started.count)
      open = (open + started).filter { $0.end.map { run.range.start < $0 } ?? (run.range.start <= $0.start) }
      return (run, open)
    }
  }
}

private struct Sleeps {
  /// In order, without overlaps.
  private let numbered: [(offset: Int, element: Cut)]

  init(presence: [Observation]) {
    let cuts = Sleep.all(in: presence).map { Cut(start: $0.range.start, end: $0.range.end, evidence: $0.evidence) }
    numbered = Array(cuts.enumerated())
  }

  func around(_ run: TimeRange) -> [Cut] {
    numbered.after(run.start) { $0.end ?? .max }.prefix { $0.element.start < run.end }.map(\.element)
  }
}

private struct Request: Hashable {
  let id: String
  let type: OwnerRequestType
  let isAsked: Bool

  var answered: Request { Request(id: id, type: type, isAsked: false) }
}

extension Observation {
  fileprivate var request: Request? {
    switch data {
    case .ownerAsked(let id, let type): Request(id: id, type: type, isAsked: true)
    case .ownerAnswered(let id, let type): Request(id: id, type: type, isAsked: false)
    default: nil
    }
  }

  fileprivate var concernsRun: Bool {
    switch data.kind {
    case .runStarted, .runAlive, .runEnded, .ownerAsked, .ownerAnswered: true
    case .sessionSeen, .sessionRemoved, .promptSent, .responseFinished, .resultViewed, .viewChanged, .viewAlive,
      .viewClosed, .spoolOpened, .spoolDropped, .spoolClosed, .inputMinute, .screenLocked, .screenUnlocked,
      .systemSlept, .systemWoke, .timezoneChanged, .pinStarted, .pinEnded:
      false
    }
  }
}

extension [Observation] {
  fileprivate var identifiers: [String] {
    inOrder().reduce(into: []) { identifiers, observation in
      if identifiers.last != observation.id { identifiers.append(observation.id) }
    }
  }
}
