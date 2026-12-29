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

public enum Timeline {
  /// Every run of every session, in order. What is recorded after `now` has not happened yet.
  public static func agentRuns(
    observations: [Observation], sessions: [SessionInfo], targets: TargetMap, settings: SettingsHistory,
    zones: ZoneHistory, range: TimeRange, now: Int64
  ) -> [AgentRun] {
    let past = observations.filter { $0.at <= now && ($0.source == .presence || $0.concernsRun) }.inOrder()
    let bySession = Dictionary(grouping: past.filter(\.concernsRun), by: \.sessionID)
    let runs = bySession.values.flatMap { RecordedRun.all(in: $0, now: now) }
    let sleeps = Sleeps(presence: past.filter { $0.source == .presence })
    let waits = waits(in: Array(bySession.values), runs: runs, sessions: sessions)
    let topLevelIDs = Dictionary(sessions.map { ($0.id, $0.topLevelID) }, uniquingKeysWith: { $1 })

    return runs.flatMap { run -> [AgentRun] in
      let cuts = ((waits[run.sessionID] ?? []) + sleeps.around(run.range)).filter { $0.range(in: run.range) != nil }
      // The day on which the run started decides, also after midnight, so that a run never changes its limit.
      let limit = settings.value(on: zones.day(at: run.range.start)).agentRunLimitSeconds
      let boundaries = targets.turnBoundaries(topLevelID: topLevelIDs[run.sessionID] ?? run.sessionID)
      return [run.range].removing(cuts.compactMap { $0.range(in: run.range) })
        .keepingFirst(milliseconds: Int64(limit) * 1000)
        .flatMap { $0.split(at: boundaries) }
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
    .sorted { ($0.range.start, $0.sessionID) < ($1.range.start, $1.sessionID) }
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

private struct RecordedRun {
  let sessionID: String
  let started: Observation
  /// The end, or the last sign of life of a run without one.
  let last: Observation
  let range: TimeRange

  var evidence: [Observation] { [started, last] }

  private init?(from started: Observation, to last: Observation, end: Int64) {
    guard let sessionID = started.sessionID else { return nil }
    self.sessionID = sessionID
    self.started = started
    self.last = last
    range = TimeRange(start: started.at, end: end)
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
      runs.append(RecordedRun(from: open.started, to: open.lastSign, end: isAlive ? now : open.lastSign.at))
    }
    return runs.compactMap(\.self)
  }
}

private struct Cut {
  let start: Int64
  /// nil: until the end of the run it is cut from, when that run was going on at the start.
  let end: Int64?
  let evidence: [Observation]

  func range(in run: TimeRange) -> TimeRange? {
    if let end { return run.intersection(TimeRange(start: start, end: end)) }
    return run.contains(start) ? TimeRange(start: start, end: run.end) : nil
  }

  /// A wait without an answer ends with the run it was asked in; when the start of that run was not recorded, nothing
  /// tells its end.
  static func waits(in history: [Observation], runEnds: [String: Int64]) -> [Cut] {
    history.indices.compactMap { index in
      let asked = history[index]
      guard let request = asked.request, request.isAsked else { return nil }
      let answer = history[index...].first { $0.request == request.answered }
      let edge = history[..<index].last { $0.data.kind == .runStarted || $0.data.kind == .runEnded }
      return Cut(
        start: asked.at, end: answer?.at ?? edge.flatMap { runEnds[$0.id] },
        evidence: [asked, answer].compactMap(\.self)
      )
    }
  }
}

private struct Sleeps {
  /// In order, without overlaps.
  private let numbered: [(offset: Int, element: Cut)]

  /// A sleep ends at its wake. When the next sleep comes first, or nothing, the wake was lost, and the sleep ends at
  /// the next presence observation, which can be that next sleep.
  init(presence: [Observation]) {
    var sleeps: [Cut] = []
    var next: Observation?
    var wake: Observation?
    for observation in presence.reversed() {
      if observation.data == .systemWoke { wake = observation }
      if observation.data == .systemSlept {
        let ending = wake ?? next
        wake = nil
        sleeps.append(
          Cut(start: observation.at, end: ending?.at ?? .max, evidence: [observation, ending].compactMap(\.self)))
      }
      next = observation
    }
    numbered = Array(sleeps.reversed().enumerated())
  }

  func around(_ run: TimeRange) -> [Cut] {
    let before = numbered.last(atOrBefore: run.start) { $0.element.end ?? .max }
    return numbered[((before?.offset ?? -1) + 1)...].prefix { $0.element.start < run.end }.map(\.element)
  }
}

private struct Request: Equatable {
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
      .systemSlept, .systemWoke, .timezoneChanged, .pinStarted, .pinEnded, .pauseStarted, .pauseEnded:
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

extension TargetSource {
  fileprivate var evidence: [String] {
    switch self {
    case .correction(let id, _), .pin(let id): [id]
    case .folderRule, .none: []
    }
  }
}
