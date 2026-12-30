public enum SessionState: Sendable, Equatable {
  case waiting(since: Int64)
  case running(since: Int64)
  case ended(at: Int64, outcome: RunOutcome)
}

public enum WorkedTime: Sendable, Equatable {
  case counting(from: Int64)
  case total(milliseconds: Int64)

  init(_ seenWork: [TimeRange], _ state: SessionState, now: Int64) {
    let total = seenWork.totalMilliseconds
    self = if case .running = state { .counting(from: now - total) } else { .total(milliseconds: total) }
  }
}

public struct Subagent: Sendable, Equatable, Identifiable {
  public let id: String
  public let title: String?
  public let state: SessionState
  public let seenWork: [TimeRange]
  public let workedTime: WorkedTime
}

public struct LiveSession: Sendable, Equatable, Identifiable {
  public static let kinds: Set<ObservationKind> = [
    .sessionSeen, .promptSent, .runStarted, .runAlive, .runEnded, .ownerAsked, .ownerAnswered, .systemSlept,
    .systemWoke,
  ]

  public let id: String
  public let title: String?
  public let folder: String?
  public let state: SessionState
  public let seenWork: [TimeRange]
  public let workedTime: WorkedTime
  public let events: [SessionEvent]
  public let subagents: [Subagent]

  // Running sessions go by when they began, so that a new turn moves none.
  public static func all(observations: [Observation], eventLimit: Int, now: Int64) -> [LiveSession] {
    let recorded = RecordedSessions(observations, now: now)
    return Dictionary(grouping: Facts.sessions(observations: observations), by: \.topLevelID)
      .compactMap { id, family in LiveSession(id, family, recorded, eventLimit: eventLimit, now: now) }
      .sorted { $0.state.rank($0.seenWork, $0.id) < $1.state.rank($1.seenWork, $1.id) }
  }

  private init?(_ id: String, _ family: [SessionInfo], _ recorded: RecordedSessions, eventLimit: Int, now: Int64) {
    guard let state = SessionState(family.compactMap { recorded.latest[$0.id] }, ownRun: recorded.latest[id]) else {
      return nil
    }
    let own = family.first { $0.id == id }
    self.id = id
    self.state = state
    title = own?.title
    folder = (own ?? family.first)?.folder(at: now)
    seenWork = family.flatMap { recorded.work[$0.id] ?? [] }.united()
    workedTime = WorkedTime(seenWork, state, now: now)
    events = Array(family.flatMap(recorded.events).sorted { ($0.at, $0.id) > ($1.at, $1.id) }.prefix(eventLimit))
    subagents = family.filter { $0.id != id }.compactMap(recorded.subagent)
      .sorted { $0.state.rank($0.seenWork, $0.id) < $1.state.rank($1.seenWork, $1.id) }
  }
}

private struct RecordedSessions {
  let latest: [String: LatestRun]
  let work: [String: [TimeRange]]
  private let past: [String: [Observation]]
  private let now: Int64

  init(_ observations: [Observation], now: Int64) {
    self.now = now
    latest = Timeline.latestRuns(observations: observations, now: now)
    let runs = Timeline.agentRuns(
      observations: observations, sessions: Facts.sessions(observations: observations),
      targets: TargetMap(turns: [:], subagents: [:]), settings: .withoutRunLimit, zones: ZoneHistory(changes: []),
      range: TimeRange(start: 0, end: .max), now: now)
    work = Dictionary(grouping: runs, by: \.sessionID).mapValues { $0.map(\.range) }
    past = observations.reduce(into: [:]) { past, observation in
      if observation.at <= now, let id = observation.sessionID { past[id, default: []].append(observation) }
    }
  }

  func events(of session: SessionInfo) -> [SessionEvent] {
    (past[session.id] ?? []).compactMap { SessionEvent($0, in: session) }
  }

  func subagent(_ session: SessionInfo) -> Subagent? {
    guard let run = latest[session.id], let state = SessionState([run], ownRun: run) else { return nil }
    let seenWork = work[session.id] ?? []
    return Subagent(
      id: session.id, title: session.title, state: state, seenWork: seenWork,
      workedTime: WorkedTime(seenWork, state, now: now))
  }
}

extension SessionState {
  public var isLive: Bool {
    switch self {
    case .waiting, .running: true
    case .ended: false
    }
  }

  fileprivate init?(_ runs: [LatestRun], ownRun: LatestRun?) {
    let states = runs.map { SessionState($0) }
    guard let first = states.min(by: { $0.rank() < $1.rank() }) else { return nil }
    if case .ended(let at, _) = first, let ownRun, case .ended(_, let outcome) = ownRun.state {
      self = .ended(at: at, outcome: outcome)
    } else {
      self = first
    }
  }

  private init(_ run: LatestRun) {
    switch run.state {
    case .waiting(let since): self = .waiting(since: since)
    case .running: self = .running(since: run.startedAt)
    case .ended(let at, let outcome): self = .ended(at: at, outcome: outcome)
    }
  }

  fileprivate func rank(_ seenWork: [TimeRange] = [], _ id: String = "") -> (Int, Int64, String) {
    switch self {
    case .waiting(let since): (0, since, id)
    case .running(let since): (1, -(seenWork.first?.start ?? since), id)
    case .ended(let at, _): (2, -at, id)
    }
  }
}

extension SettingsHistory {
  fileprivate static let withoutRunLimit = {
    let defaults = GlobalSettings.defaults
    let settings = GlobalSettings(
      idleAfterSeconds: defaults.idleAfterSeconds, attendedWaitLimitSeconds: defaults.attendedWaitLimitSeconds,
      readingSecondsPer1000Tokens: defaults.readingSecondsPer1000Tokens,
      readingLimitSeconds: defaults.readingLimitSeconds, agentRunLimitSeconds: 24 * 3600,
      roundingStepMinutes: defaults.roundingStepMinutes, roundingMode: defaults.roundingMode)
    return SettingsHistory(versions: [FromDay(startDay: "0000-01-01", value: settings)])
  }()
}
