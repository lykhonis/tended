import TrackerCore
import TrackerTestSupport

/// Everything one calculation of attention needs.
struct AttentionDay {
  let observations: [Observation]
  let appRuns: [AppRun]
  let corrections: [Correction]
  let config: ConfigHistory
  let now: Int64

  let sessions: [SessionInfo]
  let zones: ZoneHistory
  let coverage: [TimeRange]
  let targets: TargetMap
  let runs: [AgentRun]

  init(
    observations: [Observation], appRuns: [AppRun], corrections: [Correction], config: ConfigHistory, now: Int64
  ) {
    self.observations = observations
    self.appRuns = appRuns
    self.corrections = corrections
    self.config = config
    self.now = now
    sessions = Facts.sessions(observations: observations)
    zones = Facts.zones(observations: observations)
    coverage = Facts.coverage(appRuns: appRuns, now: now)
    targets = Assignment.resolve(
      observations: observations, sessions: sessions, config: config, corrections: corrections, coverage: coverage,
      zones: zones)
    runs = Timeline.agentRuns(
      observations: observations, sessions: sessions, targets: targets, settings: config.settings, zones: zones,
      range: TimeRange(start: 0, end: .max), now: now)
  }

  func attention(in range: TimeRange) -> [AttentionSegment] {
    Timeline.attention(
      observations: observations, coverage: coverage, agentRuns: runs, corrections: corrections, targets: targets,
      settings: config.settings, terms: config.terms, zones: zones, range: range, now: now,
      windows: Timeline.windows(
        observations: observations, coverage: coverage, config: config, zones: zones,
        range: TimeRange(start: 0, end: .max),
        now: now))
  }

  func with(_ observations: [Observation]) -> AttentionDay {
    AttentionDay(observations: observations, appRuns: appRuns, corrections: corrections, config: config, now: now)
  }
}

/// Two busy hours around midnight. Everything happens at the start of a slot, much of it in the same one.
struct RandomAttention {
  static let slot: Int64 = 10_000
  static let whole = stretch("01-06 23:00", "01-07 01:00")

  private static let sessions = [
    (id: "ses-a", folder: "/work/a", parent: nil), (id: "ses-child", folder: "/work/b", parent: "ses-a"),
    (id: "ses-site", folder: "/work/a/site", parent: nil), (id: "ses-b", folder: "/work/b", parent: nil),
    (id: "ses-x", folder: "/elsewhere", parent: nil), (id: "ses-play", folder: "/work/a/play", parent: nil),
  ]

  private var random: RandomConfigs<SeededGenerator>
  private var made = 0

  init(seed: UInt64) {
    random = RandomConfigs(generator: SeededGenerator(seed: seed))
  }

  mutating func day() -> AttentionDay {
    let seen = Self.sessions.map { session in
      let facts = SessionFacts(directory: session.folder, parentID: session.parent)
      return observation(.sessionSeen(facts), session: session.id, at: moment())
    }
    var observations = seen + inputs()
    for _ in 0..<random.integer(2...12) { observations += work() }
    for _ in 0..<random.integer(0...4) { observations += terminal("win-\(random.integer(1...3))") }
    for _ in 0..<random.integer(0...12) { observations.append(change()) }
    if random.chance(50) {
      let zone = ["Asia/Tokyo", "Europe/Berlin", "GMT"][random.integer(0...2)]
      observations.append(observation(.timezoneChanged(identifier: zone), at: moment()))
    }
    let appRuns = appRuns()
    for run in appRuns where random.chance(40) { observations += lock(acrossTheEndOf: run) }
    let config = ConfigHistory(versions: [
      version(1, rules(), from: "2026-01-01"), version(2, rules(), from: "2026-01-07"),
    ])
    return AttentionDay(
      observations: observations, appRuns: appRuns,
      corrections: (0..<(random.chance(50) ? random.integer(1...4) : 0)).map { correction($0) }, config: config,
      now: random.chance(60) ? Self.whole.end : moment())
  }

  mutating func shuffled(_ day: AttentionDay) -> AttentionDay {
    AttentionDay(
      observations: day.observations.shuffled(using: &random.generator),
      appRuns: day.appRuns.shuffled(using: &random.generator),
      corrections: day.corrections.shuffled(using: &random.generator), config: day.config, now: day.now)
  }

  mutating func range() -> TimeRange {
    let (one, other) = (moment(), moment())
    return TimeRange(start: min(one, other), end: max(one, other) + Self.slot)
  }

  private mutating func seconds(_ slots: ClosedRange<Int>) -> Int {
    random.integer(slots) * Int(Self.slot / 1000)
  }

  private mutating func moment() -> Int64 {
    Self.whole.start + Int64(random.integer(0...719)) * Self.slot
  }

  private mutating func later(_ moment: Int64, _ slots: ClosedRange<Int>) -> Int64 {
    moment + Int64(random.integer(slots)) * Self.slot
  }

  private mutating func session() -> String {
    Self.sessions[random.integer(0...(Self.sessions.count - 1))].id
  }

  private mutating func rules() -> ConfigDocument {
    let clients = SampleRules.rules.clients.map { client in
      ConfigClient(
        id: client.id, name: client.name, archived: false,
        terms: terms(attendedWaitLimitSeconds: random.chance(50) ? seconds(0...90) : nil), projects: client.projects,
        folders: client.folders, sites: client.sites, apps: client.apps)
    }
    return document(
      settings: .attention(
        idle: seconds(12...30), wait: seconds(0...90), reading: seconds(0...40), readingLimit: seconds(0...90)),
      clients, ignoredFolders: SampleRules.rules.ignoredFolders)
  }

  /// The identifiers do not follow the order of the times or of the input.
  private mutating func observation(_ data: ObservationData, session: String? = nil, at moment: Int64) -> Observation {
    made += 1
    return Observation(
      id: "id-\(random.integer(0...9))-\(made)", source: data.kind.sampleSource, at: moment, sessionID: session,
      data: data)
  }

  private mutating func inputs() -> [Observation] {
    (0..<random.integer(0...6)).flatMap { _ -> [Observation] in
      var at = moment()
      return (0..<random.integer(1...15)).map { _ in
        at = later(at, 0...25)
        return observation(.inputMinute(lastInputAt: at), at: at - at % 60_000)
      }
    }
  }

  /// A prompt, a run with what happens in it, and a look at its result, each of them sometimes missing. Often the owner
  /// types the prompt and leaves its session in front.
  private mutating func work() -> [Observation] {
    let session = session()
    var at = moment()
    var happened: [Observation] = []
    if random.chance(60) {
      happened.append(observation(.inputMinute(lastInputAt: at), at: at - at % 60_000))
    }
    let window = random.chance(50) ? "win-1" : nil
    if let window {
      happened.append(observation(.viewChanged(instanceID: window, focus: .focused), session: session, at: at))
    }
    if random.chance(80) {
      let prompt = ObservationData.promptSent(messageID: "msg", automation: random.chance(20))
      happened.append(observation(prompt, session: session, at: at))
    }
    at = later(at, 0...2)
    if random.chance(85) { happened.append(observation(.runStarted, session: session, at: at)) }
    for _ in 0..<random.integer(0...3) {
      let request = "req-\(random.integer(0...2))"
      at = later(at, 0...20)
      happened.append(observation(.runAlive, session: session, at: at))
      if let window { happened.append(observation(.viewAlive(instanceID: window), session: session, at: at)) }
      if random.chance(30) { happened.append(response(session, at: at)) }
      if random.chance(30) {
        happened.append(observation(.ownerAsked(requestID: request, type: .form), session: session, at: at))
        at = later(at, 0...20)
        if random.chance(80) {
          happened.append(observation(.ownerAnswered(requestID: request, type: .form), session: session, at: at))
        }
      }
    }
    at = later(at, 0...30)
    if random.chance(60) { happened.append(response(session, at: at)) }
    if random.chance(90) { happened.append(observation(.runEnded(outcome: .unknown), session: session, at: at)) }
    if random.chance(40) {
      at = later(at, 0...20)
      happened.append(observation(.resultViewed(finishedAt: at), session: session, at: at))
    }
    return happened
  }

  private mutating func response(_ session: String, at moment: Int64) -> Observation {
    observation(.responseFinished(outputTokens: random.integer(0...5) * 1000), session: session, at: moment)
  }

  private mutating func terminal(_ window: String) -> [Observation] {
    var at = moment()
    return (0..<random.integer(1...20)).map { _ in
      at = later(at, 0...12)
      let session = random.chance(85) ? session() : nil
      return switch random.integer(0...9) {
      case 0...2: observation(.viewChanged(instanceID: window, focus: .focused), session: session, at: at)
      case 3: observation(.viewChanged(instanceID: window, focus: .notFocused), session: session, at: at)
      case 4: observation(.viewChanged(instanceID: window, focus: .unknown), session: session, at: at)
      case 5: observation(.viewClosed(instanceID: window), at: at)
      default: observation(.viewAlive(instanceID: window), session: session, at: at)
      }
    }
  }

  private mutating func change() -> Observation {
    let kinds: [ObservationData] = [
      .pinStarted(clientID: "client-a", projectID: nil), .pinStarted(clientID: "client-b", projectID: "app"),
      .pinEnded, .screenLocked, .screenUnlocked, .screenUnlocked, .systemSlept, .systemWoke, .systemWoke,
    ]
    return observation(kinds[random.integer(0...(kinds.count - 1))], at: moment())
  }

  /// A lock shortly before or after the app stopped, and mostly an unlock some time later.
  private mutating func lock(acrossTheEndOf run: AppRun) -> [Observation] {
    let locked = run.lastAliveAt + Int64(random.integer(-20...3)) * Self.slot
    let lock = observation(.screenLocked, at: locked)
    return random.chance(80) ? [lock, observation(.screenUnlocked, at: later(locked, 1...120))] : [lock]
  }

  /// Stops, crashes and restarts, some of them at once.
  private mutating func appRuns() -> [AppRun] {
    guard random.chance(85) else { return [] }
    var start = random.chance(60) ? Self.whole.start : moment()
    return (0..<random.integer(1...3)).map { _ in
      let end = random.chance(40) ? Self.whole.end : later(start, 1...300)
      defer { start = later(end, 0...40) }
      return AppRun(startedAt: start, lastAliveAt: end, stoppedAt: random.chance(50) ? end : nil)
    }
  }

  private mutating func correction(_ number: Int) -> Correction {
    let start = moment()
    let isAssign = random.chance(65)
    let form = random.integer(0...3)
    return Correction(
      id: "cor-\(random.integer(0...9))-\(number)", kind: isAssign ? .assign : .exclude,
      sessionID: form < 2 ? nil : session(), startAt: form == 3 ? nil : start,
      endAt: form == 3 ? nil : later(start, 0...200),
      clientID: isAssign ? "client-\(["a", "b", "c"][number % 3])" : nil,
      projectID: nil, createdAt: Int64(random.integer(1...3)), revertedAt: random.chance(15) ? 9 : nil)
  }
}

extension ObservationKind {
  fileprivate var sampleSource: ObservationSource {
    switch self {
    case .viewChanged, .viewAlive, .viewClosed: .terminal
    case .inputMinute, .screenLocked, .screenUnlocked, .systemSlept, .systemWoke, .timezoneChanged: .presence
    case .pinStarted, .pinEnded: .manual
    default: .server
    }
  }
}
