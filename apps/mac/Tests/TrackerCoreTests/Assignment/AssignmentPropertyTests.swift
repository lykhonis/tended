import Testing
import TrackerTestSupport

@testable import TrackerCore

/// Random days in which much happens in the same moment, checked against the rules said one by one.
@Suite struct AssignmentPropertyTests {
  @Test(arguments: 0..<60 as Range<UInt64>)
  func everyDecisionIsTheOneTheRulesGive(seed: UInt64) {
    var random = RandomDays(seed: seed)
    let days = random.days()
    let targets = days.targets
    for session in RandomDays.sessionIDs {
      for slot in RandomDays.slots {
        let moment = RandomDays.moment(slot)
        #expect(
          targets.decision(sessionID: session, at: moment) == days.expected(session, at: moment),
          "\(session) at slot \(slot)")
      }
    }
  }

  @Test(arguments: 0..<60 as Range<UInt64>)
  func theOrderOfTheInputDoesNotMatter(seed: UInt64) {
    var random = RandomDays(seed: seed)
    let days = random.days()
    let shuffled = random.shuffled(days)
    #expect(shuffled.sessions == days.sessions)
    #expect(shuffled.coverage == days.coverage)
    let (first, second) = (days.targets, shuffled.targets)
    for session in RandomDays.sessionIDs {
      #expect(first.turnBoundaries(topLevelID: session) == second.turnBoundaries(topLevelID: session))
      for slot in RandomDays.slots {
        let moment = RandomDays.moment(slot)
        #expect(first.decision(sessionID: session, at: moment) == second.decision(sessionID: session, at: moment))
      }
    }
  }

  @Test(arguments: 0..<60 as Range<UInt64>)
  func aFolderRuleIsDecidedByTheFolderOfTheTurn(seed: UInt64) {
    var random = RandomDays(seed: seed)
    let targets = random.days().targets
    for session in RandomDays.sessionIDs {
      for slot in RandomDays.slots {
        let moment = RandomDays.moment(slot)
        let rule: String? =
          if case .folderRule(let path) = targets.decision(sessionID: session, at: moment).source { path } else { nil }
        let folder = targets.folder(sessionID: session, at: moment)
        if let rule {
          #expect(folder == rule || folder?.hasPrefix(rule + "/") == true, "\(session) at slot \(slot)")
        }
        if folder == nil {
          #expect(rule == nil, "\(session) at slot \(slot)")
        }
      }
    }
  }

  @Test(arguments: 0..<60 as Range<UInt64>)
  func thePinnedClientIsTheOneAPromptOfTheOwnerWouldGetFromThePin(seed: UInt64) {
    var random = RandomDays(seed: seed)
    let days = random.days()
    let appRuns = days.coverage.map { AppRun(startedAt: $0.start, lastAliveAt: $0.end, stoppedAt: $0.end) }
    for slot in RandomDays.slots {
      let moment = RandomDays.moment(slot)
      let pin = Assignment.pin(now: moment, observations: days.observations, appRuns: appRuns)
      #expect(pin == days.pinOfAPrompt(at: moment), "slot \(slot)")
    }
  }
}

private struct Days {
  let observations: [Observation]
  let corrections: [Correction]
  let appRuns: [AppRun]
  let versions: [ConfigVersion]

  let config: ConfigHistory
  /// For every path of the configuration, the history as if it held only that one.
  let onlyPath: [String: ConfigHistory]
  let sessions: [SessionInfo]
  let coverage: [TimeRange]
  let zones: ZoneHistory
  let targets: TargetMap

  init(observations: [Observation], corrections: [Correction], appRuns: [AppRun], versions: [ConfigVersion]) {
    self.observations = observations
    self.corrections = corrections
    self.appRuns = appRuns
    self.versions = versions
    config = ConfigHistory(versions: versions)
    let paths = versions.map(\.document).flatMap { document in
      document.clients.flatMap(\.folders).map(\.path) + document.ignoredFolders + document.sharedFolders.map(\.path)
    }
    onlyPath = Dictionary(
      paths.map { path in (path, ConfigHistory(versions: versions.map { $0.keeping(path) })) },
      uniquingKeysWith: { $1 })
    sessions = Facts.sessions(observations: observations)
    coverage = Facts.coverage(appRuns: appRuns, now: RandomDays.moment(RandomDays.slots.upperBound))
    zones = Facts.zones(observations: observations)
    targets = Assignment.resolve(
      observations: observations, sessions: sessions, config: config, corrections: corrections, coverage: coverage,
      zones: zones)
  }

  func pinOfAPrompt(at moment: Int64) -> Pin? {
    let prompt = Observation(
      id: "id-new", source: .server, at: moment, sessionID: "ses-new",
      data: .promptSent(messageID: "msg-new", automation: false))
    let decision = Assignment.resolve(
      observations: observations + [prompt], sessions: Facts.sessions(observations: [prompt]), config: config,
      corrections: [], coverage: coverage, zones: zones
    ).decision(sessionID: "ses-new", at: moment)
    guard case .pin = decision.source, case .client(let clientID, let projectID) = decision.target else { return nil }
    return Pin(clientID: clientID, projectID: projectID)
  }

  func expected(_ sessionID: String, at moment: Int64) -> TargetDecision {
    let none = TargetDecision(target: .unassigned, automation: false, source: .none)
    let info = sessions.first { $0.id == sessionID }
    let topLevelID = info?.topLevelID ?? sessionID
    let family = sessions.filter { $0.topLevelID == topLevelID }
    let topLevel = family.first { $0.id == topLevelID }
    guard let firstSeenAt = topLevel?.firstSeenAt ?? family.map(\.firstSeenAt).min() else { return none }

    let asked = info.map { $0.id == topLevelID ? moment : $0.firstSeenAt } ?? moment
    let prompt = latest(before: asked) { observation in
      guard case .promptSent = observation.data else { return false }
      return observation.sessionID == topLevelID
    }
    let start = prompt?.at ?? firstSeenAt
    let isAutomation = prompt.map { !$0.isOwnerPrompt(inTopLevelSession: true) } ?? false
    let isOwnerTurn = prompt != nil && !isAutomation

    func decided(_ target: Target, _ source: TargetSource) -> TargetDecision {
      TargetDecision(target: target, automation: isAutomation, source: source)
    }
    if let correction = correction(topLevelID, family.map(\.id), start: start, isOwnerTurn: isOwnerTurn) {
      let target = correction.clientID.map { Target.client(clientID: $0, projectID: correction.projectID) }
      return decided(target ?? .ignored, .correction(id: correction.id, createdAt: correction.createdAt))
    }
    if isOwnerTurn, let (id, target) = pin(at: start) { return decided(target, .pin(observationID: id)) }
    if let folder = folder(of: topLevel, at: start), let path = rulePath(folder, on: zones.day(at: start)) {
      let target = config.target(folder: folder, on: zones.day(at: start))
      return decided(target, .folderRule(path: path))
    }
    return decided(.unassigned, .none)
  }

  private func latest(before moment: Int64, where matches: (Observation) -> Bool) -> Observation? {
    observations.filter { $0.at <= moment && matches($0) }.max { ($0.at, $0.id) < ($1.at, $1.id) }
  }

  private func correction(
    _ topLevelID: String, _ family: [String], start: Int64, isOwnerTurn: Bool
  ) -> Correction? {
    corrections.filter { correction in
      let starts = correction.startAt.map { $0 <= start } ?? true
      let ends = correction.endAt.map { start < $0 } ?? true
      guard correction.revertedAt == nil, starts, ends else { return false }
      guard let sessionID = correction.sessionID else { return isOwnerTurn && correction.kind == .assign }
      return sessionID == topLevelID || family.contains(sessionID)
    }
    .max { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
  }

  private func pin(at moment: Int64) -> (String, Target)? {
    let latest = latest(before: moment) { observation in
      switch observation.data {
      case .pinStarted, .pinEnded, .screenLocked, .systemSlept: true
      default: false
      }
    }
    guard let latest, case .pinStarted(let clientID, let projectID) = latest.data else { return nil }
    let runs = coverage.filter { $0.start <= latest.at && latest.at < $0.end }
    guard !runs.isEmpty, runs.allSatisfy({ moment < $0.end }) else { return nil }
    return (latest.id, .client(clientID: clientID, projectID: projectID))
  }

  private func folder(of session: SessionInfo?, at moment: Int64) -> String? {
    let folders = session?.folders ?? []
    return (folders.last { $0.at <= moment } ?? folders.first)?.directory
  }

  /// The longest path that still gives a rule when it is the only one in the configuration.
  private func rulePath(_ folder: String, on day: LocalDay) -> String? {
    onlyPath.filter { $0.value.rule(folder: folder, on: day) != nil }.keys.max { $0.count < $1.count }
  }
}

extension ConfigVersion {
  fileprivate func keeping(_ path: String) -> ConfigVersion {
    let clients = document.clients.map { client in
      ConfigClient(
        id: client.id, name: client.name, archived: client.archived, terms: client.terms, projects: client.projects,
        folders: client.folders.filter { $0.path == path }, sites: client.sites, apps: client.apps)
    }
    let kept = ConfigDocument(
      settings: document.settings, clients: clients, ignoredFolders: document.ignoredFolders.filter { $0 == path },
      sharedFolders: document.sharedFolders.filter { $0.path == path },
      ignoredSites: document.ignoredSites, ignoredApps: document.ignoredApps, capture: document.capture)
    return ConfigVersion(
      version: version, document: kept, origin: origin, acceptedAt: acceptedAt, appliesFrom: appliesFrom,
      undone: undone)
  }
}

private struct RandomDays {
  static let slots = 0..<40
  static let sessionIDs = ["ses-1", "ses-2", "ses-3", "ses-4", "ses-5"]
  private static let folders = ["/work/a/x", "/work/a/site/docs/y", "/work/b", "/work/ab", "/play/x", "/elsewhere"]

  private var random: RandomConfigs<SeededGenerator>

  init(seed: UInt64) {
    random = RandomConfigs(generator: SeededGenerator(seed: seed))
  }

  /// Slots are half a day long.
  static func moment(_ slot: Int) -> Int64 {
    Moment("01-01 00:00").milliseconds + Int64(slot) * 43_200_000
  }

  mutating func days() -> Days {
    Days(
      observations: (0..<random.integer(10...50)).map { observation($0) },
      corrections: (0..<random.integer(0...6)).map { correction($0) },
      appRuns: (0..<random.integer(0...4)).map { _ in appRun() },
      versions: random.versions())
  }

  mutating func shuffled(_ days: Days) -> Days {
    Days(
      observations: days.observations.shuffled(using: &random.generator),
      corrections: days.corrections.shuffled(using: &random.generator),
      appRuns: days.appRuns.shuffled(using: &random.generator),
      versions: days.versions.shuffled(using: &random.generator))
  }

  private mutating func pick(_ values: [String]) -> String {
    values[random.integer(0...(values.count - 1))]
  }

  private mutating func moment() -> Int64 {
    Self.moment(random.integer(0...(Self.slots.upperBound - 1)))
  }

  private mutating func observation(_ number: Int) -> Observation {
    let id = "id-\(random.integer(0...9))-\(number)"
    let session = random.integer(0...4)
    // A parent has a lower number, and is not always seen itself.
    let parent = session > 0 && random.chance(40) ? Self.sessionIDs[(session - 1) / 2] : nil
    let at = moment()
    func make(_ source: ObservationSource, _ data: ObservationData) -> Observation {
      Observation(
        id: id, source: source, at: at, sessionID: source == .server ? Self.sessionIDs[session] : nil, data: data)
    }
    switch random.integer(0...11) {
    case 0...2:
      let created = random.chance(20) ? moment() : nil
      return make(.server, .sessionSeen(SessionFacts(directory: pick(Self.folders), createdAt: created)))
    case 3: return make(.server, .sessionSeen(SessionFacts(parentID: parent, title: "Title \(number)")))
    case 4...6: return make(.server, .promptSent(messageID: "msg-\(number)", automation: random.chance(25)))
    case 7...8: return make(.manual, .pinStarted(clientID: "client-\(random.integer(0...2))", projectID: nil))
    case 9: return make(.manual, .pinEnded)
    case 10: return make(.presence, random.chance(50) ? .screenLocked : .systemSlept)
    default: return make(.presence, .timezoneChanged(identifier: pick(["GMT", "Asia/Tokyo", "America/New_York"])))
    }
  }

  private mutating func correction(_ number: Int) -> Correction {
    let hasRange = random.chance(60)
    let start = moment()
    let isAssign = random.chance(70)
    return Correction(
      id: "cor-\(random.integer(0...9))-\(number)", kind: isAssign ? .assign : .exclude,
      sessionID: hasRange && random.chance(50) ? nil : pick(Self.sessionIDs), startAt: hasRange ? start : nil,
      endAt: hasRange ? start + Int64(random.integer(1...12)) * 43_200_000 : nil,
      clientID: isAssign ? "client-c\(number)" : nil, projectID: random.chance(50) ? "app" : nil,
      createdAt: Int64(random.integer(1...3)), revertedAt: random.chance(20) ? 9 : nil)
  }

  private mutating func appRun() -> AppRun {
    let start = moment()
    let end = start + Int64(random.integer(0...20)) * 43_200_000
    return AppRun(startedAt: start, lastAliveAt: end, stoppedAt: random.chance(50) ? end : nil)
  }
}
