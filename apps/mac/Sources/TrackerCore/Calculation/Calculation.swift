/// The one entry point. It runs the steps in their order and holds no rule of its own.
public enum Calculation {
  private static let always = TimeRange(start: .min, end: .max)
  /// An input is stored under the start of its minute, up to this much before it.
  private static let inputMinuteSeconds = 60

  /// Calculates over everything it is given and returns what lies in the range.
  public static func run(_ input: CalculationInput) -> CalculationResult {
    let uncut = timeline(of: input)
    let placed = UnassignedPlaces(
      attention: uncut.attention, agentRuns: uncut.agentRuns, sessions: uncut.sessions, targets: uncut.targets,
      range: input.range)
    let attention = uncut.attention.within(input.range)
    // Cutting, to the range or where the app stopped, changes what starts first.
    let agentRuns = uncut.agentRuns.within(input.range).inOrder()
    let clock = uncut.clock.within(input.range).inOrder()
    let turns =
      TurnTarget.prompted(
        in: input.range, now: input.now, observations: uncut.observations, sessions: uncut.sessions,
        targets: uncut.targets)
      + TurnTarget.opening(
        in: input.range, observations: uncut.observations, sessions: uncut.sessions, targets: uncut.targets)
    let shared = Billing.sharedSessions(
      attention: attention, agentRuns: agentRuns, turns: turns, sessions: uncut.sessions)
    return CalculationResult(
      sessions: uncut.sessions.behind(attention, agentRuns), attention: attention, agentRuns: agentRuns, clock: clock,
      lines: Billing.lines(
        clock: clock, sessions: uncut.sessions, shared: shared, settings: uncut.settings, terms: uncut.terms,
        zones: uncut.zones),
      unassigned: UnassignedDay.all(attention: attention, agentRuns: agentRuns, zones: uncut.zones),
      places: placed.days(zones: uncut.zones), windows: uncut.windows.within(input.range), sharedSessions: shared,
      now: NowState(attention: uncut.attention, now: input.now, targets: uncut.targets))
  }

  static func upToAgentRuns(of input: CalculationInput) -> CalculationRuns {
    let observations = Facts.effective(observations: input.observations, imports: input.imports)
    let sessions = Facts.sessions(observations: observations)
    let zones = Facts.zones(observations: observations)
    let coverage = Facts.coverage(appRuns: input.appRuns, now: input.now)
    let targets = Assignment.resolve(
      observations: observations, sessions: sessions, config: input.config, corrections: input.corrections,
      coverage: coverage, zones: zones)
    let agentRuns = Timeline.agentRuns(
      observations: observations, sessions: sessions, targets: targets, settings: input.config.settings, zones: zones,
      range: always, now: input.now)
    return CalculationRuns(
      observations: observations, sessions: sessions, targets: targets, zones: zones, coverage: coverage,
      agentRuns: agentRuns)
  }

  static func timeline(of input: CalculationInput) -> CalculationTimeline {
    let (settings, terms) = (input.config.settings, input.config.terms)
    let runs = upToAgentRuns(of: input)
    let windows = Timeline.windows(
      observations: runs.observations, coverage: runs.coverage, config: input.config, zones: runs.zones, range: always,
      now: input.now)
    let attention = Timeline.attention(
      observations: runs.observations, coverage: runs.coverage, agentRuns: runs.agentRuns,
      corrections: input.corrections, targets: runs.targets, settings: settings, terms: terms, zones: runs.zones,
      range: always, now: input.now, windows: windows)
    let clock = BillableClock.build(
      attention: attention, agentRuns: runs.agentRuns, settings: settings, terms: terms, zones: runs.zones
    ).estimatingAgentTime(outside: runs.coverage)
    return CalculationTimeline(
      observations: runs.observations, sessions: runs.sessions, targets: runs.targets, zones: runs.zones,
      settings: settings, terms: terms, agentRuns: runs.agentRuns, windows: windows, attention: attention,
      clock: clock)
  }

  /// How far outside a range observations can still change what is inside it: the longest limit of any day.
  public static func marginSeconds(config: ConfigHistory) -> Int {
    // A value changes only where a version starts. Before the first one the defaults apply.
    let days = ["0000-01-01"] + config.versions.map(\.appliesFrom)
    let clientIDs = Set(config.versions.flatMap(\.document.clients).map(\.id))
    let settings = days.map { (day: $0, settings: config.settings.value(on: $0)) }
    let waits = settings.flatMap { day, settings in
      [settings.attendedWaitLimitSeconds]
        + clientIDs.map { config.terms.value(clientID: $0, on: day, settings: settings).attendedWaitLimitSeconds }
    }
    let idle = settings.map(\.settings.idleAfterSeconds).max() ?? 0
    let reading = settings.map(\.settings.readingLimitSeconds).max() ?? 0
    return max(idle, reading, SignOfLife.timeoutSeconds, (waits.max() ?? 0) + idle) + inputMinuteSeconds
  }
}

struct CalculationRuns {
  let observations: [Observation]
  let sessions: [SessionInfo]
  let targets: TargetMap
  let zones: ZoneHistory
  let coverage: [TimeRange]
  let agentRuns: [AgentRun]
}

struct CalculationTimeline {
  let observations: [Observation]
  let sessions: [SessionInfo]
  let targets: TargetMap
  let zones: ZoneHistory
  let settings: SettingsHistory
  let terms: TermsHistory
  let agentRuns: [AgentRun]
  let windows: [WindowStretch]
  let attention: [AttentionSegment]
  let clock: [ClockSegment]
}

/// A stretch of a result that can be cut to a range.
private protocol Stretch {
  var range: TimeRange { get }
  func with(range: TimeRange) -> Self
}

extension Array where Element: Stretch {
  fileprivate func within(_ range: TimeRange) -> [Element] {
    compactMap { element in element.range.intersection(range).map { element.with(range: $0) } }
  }
}

extension AttentionSegment: Stretch {
  fileprivate func with(range: TimeRange) -> AttentionSegment {
    AttentionSegment(
      range: range, kind: kind, sessionID: sessionID, target: target, basis: basis, reason: reason, evidence: evidence)
  }
}

extension AgentRun: Stretch {
  fileprivate func with(range: TimeRange) -> AgentRun {
    AgentRun(sessionID: sessionID, range: range, target: target, automation: automation, evidence: evidence)
  }
}

extension ClockSegment: Stretch {
  fileprivate func with(range: TimeRange) -> ClockSegment { with(range: range, basis: nil) }
}

extension WindowStretch: Stretch {
  fileprivate func with(range: TimeRange) -> WindowStretch {
    WindowStretch(range: range, observationID: observationID, window: window, shown: shown, decision: decision)
  }
}

extension [SessionInfo] {
  /// The sessions that have attention or a run, and their top-level sessions.
  fileprivate func behind(_ attention: [AttentionSegment], _ agentRuns: [AgentRun]) -> [SessionInfo] {
    let used = Set(attention.compactMap(\.sessionID) + agentRuns.map(\.sessionID))
    let topLevel = Set(filter { used.contains($0.id) }.map(\.topLevelID))
    return filter { used.contains($0.id) || topLevel.contains($0.id) }
  }
}
