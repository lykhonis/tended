import Testing
import TrackerCore
import TrackerTestSupport

/// Random days with subagents, waits, sleeps and crashes, checked against the rules said slot by slot.
@Suite struct AgentRunPropertyTests {
  @Test(arguments: 0..<80 as Range<UInt64>)
  func everyMomentIsCountedAsTheRulesSay(seed: UInt64) {
    var random = RandomRuns(seed: seed)
    let day = random.day()
    let runs = day.agentRuns(in: RandomRuns.whole)
    for session in RandomRuns.sessionIDs {
      #expect(Counted.moments(runs.filter { $0.sessionID == session }) == day.expected(session), "\(session)")
    }
  }

  @Test(arguments: 0..<80 as Range<UInt64>)
  func piecesNeverOverlapAndStayWithinTheLimitOfTheirRun(seed: UInt64) {
    var random = RandomRuns(seed: seed)
    let day = random.day()
    let runs = day.agentRuns(in: RandomRuns.whole)
    #expect(runs.allSatisfy { $0.range.start < $0.range.end })
    for session in RandomRuns.sessionIDs {
      let pieces = runs.filter { $0.sessionID == session }.map(\.range)
      #expect(zip(pieces, pieces.dropFirst()).allSatisfy { $0.end <= $1.start })
      for start in day.starts(of: session) {
        let next = day.starts(of: session).filter { $0 > start }.min() ?? .max
        let total = pieces.filter { start <= $0.start && $0.start < next }.reduce(0) { $0 + $1.end - $1.start }
        #expect(total <= day.limit(at: start))
      }
    }
  }

  @Test(arguments: 0..<80 as Range<UInt64>)
  func theOrderOfTheInputDoesNotMatter(seed: UInt64) {
    var random = RandomRuns(seed: seed)
    let day = random.day()
    #expect(random.shuffled(day).agentRuns(in: RandomRuns.whole) == day.agentRuns(in: RandomRuns.whole))
  }

  @Test(arguments: 0..<80 as Range<UInt64>)
  func aRangeGivesThatPartOfTheWhole(seed: UInt64) {
    var random = RandomRuns(seed: seed)
    let day = random.day()
    let part = random.range()
    let expected = day.agentRuns(in: RandomRuns.whole).compactMap { run -> AgentRun? in
      let start = max(run.range.start, part.start)
      let end = min(run.range.end, part.end)
      guard start < end else { return nil }
      return AgentRun(
        sessionID: run.sessionID, range: TimeRange(start: start, end: end), target: run.target,
        automation: run.automation, evidence: run.evidence)
    }
    .sorted { ($0.range.start, $0.sessionID) < ($1.range.start, $1.sessionID) }
    #expect(day.agentRuns(in: part) == expected)
    #expect(day.agentRuns(in: part, from: day.withoutCuts(startingAfter: part)) == expected)
  }
}

private struct Counted: Equatable {
  let target: Target
  let automation: Bool
  let times: Int

  static func moments(_ runs: [AgentRun]) -> [Int64: Counted] {
    runs.reduce(into: [:]) { counted, run in
      for moment in stride(from: run.range.start, to: run.range.end, by: Int(RandomRuns.slot)) {
        counted[moment] = Counted(
          target: run.target, automation: run.automation, times: (counted[moment]?.times ?? 0) + 1)
      }
    }
  }
}

private struct RunDay {
  let observations: [Observation]
  let config: ConfigHistory
  let now: Int64

  private let known: [Observation]
  private let sessions: [SessionInfo]
  private let zones: ZoneHistory
  private let targets: TargetMap

  init(observations: [Observation], config: ConfigHistory, now: Int64) {
    self.observations = observations
    self.config = config
    self.now = now
    known = observations.filter { $0.at <= now }.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    sessions = Facts.sessions(observations: observations)
    zones = Facts.zones(observations: observations)
    targets = Assignment.resolve(
      observations: observations, sessions: sessions, config: config, corrections: [], coverage: [RandomRuns.whole],
      zones: zones)
  }

  func agentRuns(in range: TimeRange, from loaded: [Observation]? = nil) -> [AgentRun] {
    Timeline.agentRuns(
      observations: loaded ?? observations, sessions: sessions, targets: targets, settings: config.settings,
      zones: zones,
      range: range, now: now)
  }

  /// Presence is kept up to the first sleep or wake after the range, which can end a sleep that is open there.
  func withoutCuts(startingAfter range: TimeRange) -> [Observation] {
    let later = known.filter { $0.at >= range.end }
    let closing = later.firstIndex { $0.data == .systemSlept || $0.data == .systemWoke } ?? later.endIndex
    let dropped = later.enumerated().filter { index, observation in
      if case .ownerAsked = observation.data { return true }
      return observation.source == .presence && index > closing
    }
    let ids = Set(dropped.map(\.element.id))
    return observations.filter { !ids.contains($0.id) }
  }

  func starts(of session: String) -> [Int64] {
    known.filter { $0.sessionID == session && $0.data == .runStarted }.map(\.at)
  }

  func limit(at moment: Int64) -> Int64 {
    Int64(config.settings.value(on: zones.day(at: moment)).agentRunLimitSeconds) * 1000
  }

  func expected(_ session: String) -> [Int64: Counted] {
    var counted: [Int64: Counted] = [:]
    var spent: [String: Int64] = [:]
    for moment in stride(from: RandomRuns.whole.start, to: min(now, RandomRuns.whole.end), by: Int(RandomRuns.slot)) {
      guard let start = known.last(where: { $0.at <= moment && $0.isEdge(of: session) }), start.data == .runStarted,
        moment < end(ofRunFrom: start), !isAsleep(at: moment), !isWaiting(session, at: moment, runStart: start.at),
        spent[start.id, default: 0] < limit(at: start.at)
      else { continue }
      spent[start.id, default: 0] += RandomRuns.slot
      let decision = targets.decision(sessionID: session, at: moment)
      counted[moment] = Counted(target: decision.target, automation: decision.automation, times: 1)
    }
    return counted
  }

  private func after(_ observation: Observation) -> [Observation] {
    known.filter { (observation.at, observation.id) < ($0.at, $0.id) }
  }

  private func end(ofRunFrom start: Observation) -> Int64 {
    let later = after(start).filter { $0.sessionID == start.sessionID }
    let next = later.first { $0.isEdge(of: start.sessionID) }
    if let next, next.data != .runStarted { return next.at }
    let signs = later.filter { sign in
      sign.data == .runAlive && next.map { (sign.at, sign.id) < ($0.at, $0.id) } ?? true
    }
    let lastSign = signs.last?.at ?? start.at
    return next == nil && now - lastSign <= 150_000 ? now : lastSign
  }

  private func isAsleep(at moment: Int64) -> Bool {
    known.contains { slept in
      guard slept.data == .systemSlept, slept.at <= moment else { return false }
      let later = after(slept).filter { $0.source == .presence }
      let change = later.first { $0.data == .systemWoke || $0.data == .systemSlept }
      let end = change?.data == .systemWoke ? change : later.first
      return moment < end?.at ?? .max
    }
  }

  private func isWaiting(_ session: String, at moment: Int64, runStart: Int64) -> Bool {
    known.contains { asked in
      guard case .ownerAsked(let request, _) = asked.data, asked.at <= moment, let waiting = asked.sessionID,
        isSame(session, orAbove: waiting)
      else { return false }
      let answer = after(asked).first { other in
        guard case .ownerAnswered(request, _) = other.data else { return false }
        return other.sessionID == waiting
      }
      if let answer { return moment < answer.at }
      let edge = known.last { ($0.at, $0.id) < (asked.at, asked.id) && $0.isEdge(of: waiting) }
      if let edge, edge.data == .runStarted { return moment < end(ofRunFrom: edge) }
      return runStart <= asked.at
    }
  }

  private func isSame(_ session: String, orAbove other: String) -> Bool {
    if session == other { return true }
    guard let parent = sessions.first(where: { $0.id == other })?.parentID else { return false }
    return isSame(session, orAbove: parent)
  }
}

extension Observation {
  fileprivate func isEdge(of session: String?) -> Bool {
    guard sessionID == session else { return false }
    switch data {
    case .runStarted, .runEnded: return true
    default: return false
    }
  }
}

private struct RandomRuns {
  static let slot: Int64 = 10_000
  static let sessionIDs = ["ses-1", "ses-2", "ses-3", "ses-4", "ses-5"]
  static let whole = stretch("01-06 23:30", "01-07 00:30")
  private static let parents = ["ses-2": "ses-1", "ses-3": "ses-2", "ses-4": "ses-1"]

  private var random: RandomConfigs<SeededGenerator>

  init(seed: UInt64) {
    random = RandomConfigs(generator: SeededGenerator(seed: seed))
  }

  mutating func day() -> RunDay {
    let known = Self.sessionIDs.enumerated().map { number, session in
      let facts = SessionFacts(directory: number == 4 ? "/work/b" : "/work/a", parentID: Self.parents[session])
      // A subagent is seen at some time during the day, so it can belong to any turn.
      return observation(number, .sessionSeen(facts), session: session)
    }
    let happened = (0..<random.integer(20...90)).map { event(known.count + $0) }
    let config = ConfigHistory(versions: [
      version(1, rules(), from: "2026-01-01"), version(2, rules(), from: "2026-01-07"),
    ])
    let now = random.chance(50) ? Self.whole.end : moment()
    return RunDay(observations: known + happened, config: config, now: now)
  }

  mutating func shuffled(_ day: RunDay) -> RunDay {
    RunDay(observations: day.observations.shuffled(using: &random.generator), config: day.config, now: day.now)
  }

  mutating func range() -> TimeRange {
    let (one, other) = (moment(), moment())
    return TimeRange(start: min(one, other), end: max(one, other))
  }

  private mutating func rules() -> ConfigDocument {
    document(
      settings: .limitingRuns(to: random.integer(6...90) * 10), SampleRules.rules.clients,
      ignoredFolders: SampleRules.rules.ignoredFolders)
  }

  private mutating func moment() -> Int64 {
    Self.whole.start + Int64(random.integer(0...359)) * Self.slot
  }

  private mutating func observation(_ number: Int, _ data: ObservationData, session: String? = nil) -> Observation {
    // The identifiers do not follow the order of the times or of the input.
    let source = data.source
    return Observation(
      id: "id-\(random.integer(0...9))-\(number)", source: source, at: moment(),
      sessionID: source == .server ? session ?? Self.sessionIDs[random.integer(0...4)] : nil, data: data)
  }

  private mutating func event(_ number: Int) -> Observation {
    let request = "req-\(random.integer(0...4))"
    let data: ObservationData =
      switch random.integer(0...24) {
      case 0...3: .runStarted
      case 4...9: .runAlive
      case 10...11: .runEnded(outcome: .unknown)
      case 12...13: .ownerAsked(requestID: request, type: .permission)
      case 14...15: .ownerAnswered(requestID: request, type: .permission)
      case 16...19: .promptSent(messageID: "msg-\(number)", automation: random.chance(40))
      case 20: .pinStarted(clientID: "client-b", projectID: nil)
      case 21: .systemSlept
      case 22: random.chance(70) ? .systemWoke : .screenLocked
      case 23: .inputMinute(lastInputAt: 0)
      default: .timezoneChanged(identifier: "Asia/Tokyo")
      }
    return observation(number, data)
  }
}

extension ObservationData {
  fileprivate var source: ObservationSource {
    switch self {
    case .pinStarted: .manual
    case .systemSlept, .systemWoke, .screenLocked, .inputMinute, .timezoneChanged: .presence
    default: .server
    }
  }
}
