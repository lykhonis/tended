import Foundation
import TrackerCore

/// A time written as `10:30` or `10:30:15` on the first invented day, or as `01-06 10:30` on another. All are in GMT.
struct Moment: ExpressibleByStringLiteral {
  static let firstDay = "2026-01-05"

  let milliseconds: Int64

  init(stringLiteral text: String) {
    let parts = text.split(separator: " ")
    let day = parts.count == 2 ? "2026-\(parts[0])" : Self.firstDay
    let time = parts[parts.count - 1]
    let seconds = time.count == 5 ? ":00" : ""
    guard let date = try? Date("\(day)T\(time)\(seconds)Z", strategy: .iso8601) else {
      preconditionFailure("not a time: \(text)")
    }
    milliseconds = Int64(date.timeIntervalSince1970) * 1000
  }

  init(milliseconds: Int64) {
    self.milliseconds = milliseconds
  }
}

/// Invented days, written as what happened on them.
struct DayBuilder {
  var config = ConfigHistory(versions: [])
  /// The app runs through all invented days, unless a test says otherwise.
  var appRuns = [DayBuilder.run(from: "00:00", stopped: "01-31 00:00")]
  var imports: [ImportRecord] = []
  private(set) var observations: [Observation] = []
  private(set) var corrections: [Correction] = []

  static func run(from start: Moment, alive: Moment? = nil, stopped: Moment? = nil) -> AppRun {
    AppRun(
      startedAt: start.milliseconds, lastAliveAt: (alive ?? stopped ?? start).milliseconds,
      stoppedAt: stopped?.milliseconds)
  }

  /// Without an identifier, observations of one moment come in the order in which they were added.
  mutating func add(
    _ data: ObservationData, from source: ObservationSource = .server, session: String? = nil, at moment: Moment,
    id: String? = nil
  ) {
    let next = String(format: "id-%05d", observations.count)
    observations.append(
      Observation(id: id ?? next, source: source, at: moment.milliseconds, sessionID: session, data: data))
  }

  mutating func seen(
    _ session: String, folder: String? = nil, parent: String? = nil, title: String? = nil, created: Moment? = nil,
    at moment: Moment, id: String? = nil
  ) {
    let facts = SessionFacts(directory: folder, parentID: parent, title: title, createdAt: created?.milliseconds)
    add(.sessionSeen(facts), session: session, at: moment, id: id)
  }

  mutating func prompt(_ session: String, at moment: Moment, automation: Bool = false, id: String? = nil) {
    let message = "msg-\(observations.count)"
    add(.promptSent(messageID: message, automation: automation), session: session, at: moment, id: id)
  }

  /// Without an end the run stays open.
  mutating func agentRun(
    _ session: String, from start: Moment, until end: Moment? = nil, outcome: RunOutcome = .succeeded
  ) {
    add(.runStarted, session: session, at: start)
    if let end { add(.runEnded(outcome: outcome), session: session, at: end) }
  }

  /// Without an answer the wait stays open.
  mutating func wait(_ session: String, request: String = "req-1", from asked: Moment, until answered: Moment? = nil) {
    add(.ownerAsked(requestID: request, type: .form), session: session, at: asked)
    if let answered { add(.ownerAnswered(requestID: request, type: .form), session: session, at: answered) }
  }

  /// Without a wake only the sleep is recorded.
  mutating func sleep(from slept: Moment, until woke: Moment? = nil) {
    add(.systemSlept, from: .presence, at: slept)
    if let woke { add(.systemWoke, from: .presence, at: woke) }
  }

  mutating func pin(_ clientID: String, project: String? = nil, at moment: Moment, id: String? = nil) {
    add(.pinStarted(clientID: clientID, projectID: project), from: .manual, at: moment, id: id)
  }

  mutating func front(_ window: WindowFront, at moment: Moment, id: String? = nil) {
    add(.windowFront(window), from: .window, at: moment, id: id)
  }

  /// The last input of the minute that each moment lies in.
  mutating func input(_ moments: Moment...) {
    for moment in moments {
      let minute = Moment(milliseconds: moment.milliseconds - moment.milliseconds % 60_000)
      add(.inputMinute(lastInputAt: moment.milliseconds), from: .presence, at: minute)
    }
  }

  /// An input every minute, at both ends too.
  mutating func busy(from start: Moment, until end: Moment) {
    for minute in stride(from: start.milliseconds, through: end.milliseconds, by: 60_000) {
      input(Moment(milliseconds: minute))
    }
  }

  mutating func view(
    _ session: String?, _ focus: TerminalFocus = .focused, in window: String = "win-1", at moment: Moment,
    id: String? = nil
  ) {
    add(.viewChanged(instanceID: window, focus: focus), from: .terminal, session: session, at: moment, id: id)
  }

  /// A sign of life every minute, at both ends too.
  mutating func viewAlive(
    _ session: String?, in window: String = "win-1", from start: Moment, until end: Moment? = nil
  ) {
    for minute in stride(from: start.milliseconds, through: (end ?? start).milliseconds, by: 60_000) {
      let moment = Moment(milliseconds: minute)
      add(.viewAlive(instanceID: window), from: .terminal, session: session, at: moment)
    }
  }

  /// Focused on the session all the time.
  mutating func inFront(_ session: String?, in window: String = "win-1", from start: Moment, until end: Moment) {
    view(session, in: window, at: start)
    viewAlive(session, in: window, from: start, until: end)
  }

  mutating func response(_ session: String, tokens: Int, at moment: Moment) {
    add(.responseFinished(outputTokens: tokens), session: session, at: moment)
  }

  mutating func look(_ session: String, at moment: Moment) {
    add(.resultViewed(finishedAt: moment.milliseconds), session: session, at: moment)
  }

  /// Without an end the screen stays locked.
  mutating func lock(from locked: Moment, until unlocked: Moment? = nil) {
    add(.screenLocked, from: .presence, at: locked)
    if let unlocked { add(.screenUnlocked, from: .presence, at: unlocked) }
  }

  /// Gives the client, or excludes when there is none.
  mutating func correct(
    _ id: String, to clientID: String?, project: String? = nil, session: String? = nil, from start: Moment? = nil,
    until end: Moment? = nil, created: Moment, reverted: Moment? = nil
  ) {
    corrections.append(
      Correction(
        id: id, kind: clientID == nil ? .exclude : .assign, sessionID: session, startAt: start?.milliseconds,
        endAt: end?.milliseconds, clientID: clientID, projectID: project, createdAt: created.milliseconds,
        revertedAt: reverted?.milliseconds))
  }

  /// A form that the store refuses.
  mutating func assignToNoClient(_ id: String, from start: Moment, until end: Moment, created: Moment) {
    corrections.append(
      Correction(
        id: id, kind: .assign, sessionID: nil, startAt: start.milliseconds, endAt: end.milliseconds, clientID: nil,
        projectID: nil, createdAt: created.milliseconds, revertedAt: nil))
  }

  func targets(now: Moment = "01-31 00:00") -> TargetMap {
    Assignment.resolve(
      observations: observations, sessions: Facts.sessions(observations: observations), config: config,
      corrections: corrections, coverage: Facts.coverage(appRuns: appRuns, now: now.milliseconds),
      zones: Facts.zones(observations: observations))
  }

  func agentRuns(
    from start: Moment = "00:00", until end: Moment = "01-31 00:00", now: Moment = "01-31 00:00"
  ) -> [AgentRun] {
    Timeline.agentRuns(
      observations: observations, sessions: Facts.sessions(observations: observations), targets: targets(now: now),
      settings: config.settings, zones: Facts.zones(observations: observations),
      range: TimeRange(start: start.milliseconds, end: end.milliseconds), now: now.milliseconds)
  }

  func windows(
    from start: Moment = "00:00", until end: Moment = "01-31 00:00", now: Moment = "01-31 00:00"
  ) -> [WindowStretch] {
    Timeline.windows(
      observations: observations, coverage: Facts.coverage(appRuns: appRuns, now: now.milliseconds), config: config,
      zones: Facts.zones(observations: observations),
      range: TimeRange(start: start.milliseconds, end: end.milliseconds), now: now.milliseconds)
  }

  func attention(
    from start: Moment = "00:00", until end: Moment = "01-31 00:00", now: Moment = "01-31 00:00"
  ) -> [AttentionSegment] {
    Timeline.attention(
      observations: observations, coverage: Facts.coverage(appRuns: appRuns, now: now.milliseconds),
      agentRuns: agentRuns(now: now), corrections: corrections, targets: targets(now: now),
      settings: config.settings, terms: config.terms, zones: Facts.zones(observations: observations),
      range: TimeRange(start: start.milliseconds, end: end.milliseconds), now: now.milliseconds,
      windows: windows(now: now))
  }

  func input(from start: Moment, until end: Moment, now: Moment = "01-31 00:00") -> CalculationInput {
    CalculationInput(
      observations: observations, imports: imports, appRuns: appRuns, corrections: corrections, config: config,
      range: TimeRange(start: start.milliseconds, end: end.milliseconds), now: now.milliseconds)
  }

  func result(
    from start: Moment = "00:00", until end: Moment = "01-31 00:00", now: Moment = "01-31 00:00"
  ) -> CalculationResult {
    Calculation.run(input(from: start, until: end, now: now))
  }
}
