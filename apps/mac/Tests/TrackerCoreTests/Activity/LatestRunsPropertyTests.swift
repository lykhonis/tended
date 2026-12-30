import Testing
import TrackerTestSupport

@testable import TrackerCore

@Suite struct LatestRunsPropertyTests {
  @Test(arguments: 0..<200 as Range<UInt64>)
  func theRunsThatGoOnAreTheSameInBothReadings(seed: UInt64) {
    var random = RandomHistory(seed: seed)
    let day = random.day()
    let ending = Set(day.agentRuns.filter { $0.range.end == day.now }.map(\.sessionID))
    for session in ending {
      #expect(day.latest[session]?.isLive == true, "\(session) ends at now and is not live")
    }
    for session in day.comparedSessions {
      #expect(ending.contains(session), "\(session) is running and does not end at now")
    }
  }

  @Test func someOfTheDaysCompareARunningSession() {
    var compared = 0
    for seed in 0..<200 as Range<UInt64> {
      var random = RandomHistory(seed: seed)
      let day = random.day()
      compared += day.comparedSessions.count
    }
    #expect(compared > 0)
  }
}

extension LatestRun {
  fileprivate var isLive: Bool {
    switch state {
    case .running, .waiting: true
    case .ended: false
    }
  }

  fileprivate var isRunning: Bool {
    if case .running = state { true } else { false }
  }
}

private struct HistoryDay {
  let now: Int64
  let latest: [String: LatestRun]
  let agentRuns: [AgentRun]
  private let parents: [String: String]
  private let observations: [Observation]

  init(observations: [Observation], now: Int64) {
    self.now = now
    self.observations = observations
    let sessions = Facts.sessions(observations: observations)
    let zones = Facts.zones(observations: observations)
    let config = ConfigHistory(versions: [
      version(1, document(settings: .limitingRuns(to: 24 * 3600), SampleRules.rules.clients), from: "2026-01-01")
    ])
    let targets = Assignment.resolve(
      observations: observations, sessions: sessions, config: config, corrections: [],
      coverage: [RandomHistory.whole], zones: zones)
    latest = Timeline.latestRuns(observations: observations, now: now)
    agentRuns = Timeline.agentRuns(
      observations: observations, sessions: sessions, targets: targets, settings: config.settings, zones: zones,
      range: TimeRange(start: 0, end: .max), now: now)
    parents = Dictionary(sessions.compactMap { session in session.parentID.map { (session.id, $0) } }) { $1 }
  }

  var comparedSessions: [String] {
    latest.keys.filter {
      latest[$0]?.isRunning == true && !hasWaiting(below: $0) && !hasRequestBeforeFirstRun(below: $0)
    }
  }

  func hasRequestBeforeFirstRun(below session: String) -> Bool {
    latest.keys.contains { id in
      (id == session || line(of: id).dropFirst().contains(session)) && asksBeforeFirstRunThatStartsLater(id)
    }
  }

  private func asksBeforeFirstRunThatStartsLater(_ session: String) -> Bool {
    let past = observations.filter { $0.sessionID == session && $0.at <= now }
    guard let firstStart = past.filter({ $0.data == .runStarted }).map(\.at).min() else { return false }
    return past.contains { asked in
      guard case .ownerAsked(let request, _) = asked.data, asked.at < firstStart else { return false }
      return !past.contains { answer in
        if case .ownerAnswered(request, _) = answer.data { true } else { false }
      }
    }
  }

  private func line(of session: String) -> [String] {
    var line = [session]
    while let parent = parents[line[line.count - 1]], !line.contains(parent) { line.append(parent) }
    return line
  }

  func hasWaiting(below session: String) -> Bool {
    latest.contains { id, run in
      guard case .waiting = run.state else { return false }
      return line(of: id).dropFirst().contains(session)
    }
  }
}

// `now` is in the middle of a slot, so no observation is at `now`.
private struct RandomHistory {
  static let slot: Int64 = 10_000
  static let whole = stretch("01-06 23:30", "01-07 00:30")
  private static let sessionIDs = ["ses-1", "ses-2", "ses-3", "ses-4", "ses-5"]
  private static let parents = ["ses-2": "ses-1", "ses-3": "ses-2", "ses-4": "ses-1"]

  private var random: RandomConfigs<SeededGenerator>

  init(seed: UInt64) {
    random = RandomConfigs(generator: SeededGenerator(seed: seed))
  }

  mutating func day() -> HistoryDay {
    let known = Self.sessionIDs.enumerated().map { number, session in
      let facts = SessionFacts(directory: "/work/a", parentID: Self.parents[session])
      return observation(number, .sessionSeen(facts), session: session)
    }
    let happened = (0..<random.integer(10...60)).map { event(known.count + $0) }
    return HistoryDay(observations: known + happened, now: moment() + Self.slot / 2)
  }

  private mutating func moment() -> Int64 {
    Self.whole.start + Int64(random.integer(0...359)) * Self.slot
  }

  private mutating func observation(_ number: Int, _ data: ObservationData, session: String? = nil) -> Observation {
    Observation(
      id: "id-\(random.integer(0...9))-\(number)", source: .server, at: moment(),
      sessionID: session ?? Self.sessionIDs[random.integer(0...4)], data: data)
  }

  private mutating func event(_ number: Int) -> Observation {
    let request = "req-\(random.integer(0...4))"
    let data: ObservationData =
      switch random.integer(0...19) {
      case 0...4: .runStarted
      case 5...11: .runAlive
      case 12...13: .runEnded(outcome: .unknown)
      case 14...15: .ownerAsked(requestID: request, type: .permission)
      case 16...17: .ownerAnswered(requestID: request, type: .permission)
      default: .promptSent(messageID: "msg-\(number)", automation: random.chance(40))
      }
    return observation(number, data)
  }
}
