import Foundation
import TrackerCore
import TrackerTestSupport

/// Random days of attention and runs, with prices, rounding and projects that change from day to day.
struct RandomBilling {
  private var attention: RandomAttention
  private var random: RandomConfigs<SeededGenerator>
  private var naming: RandomConfigs<SeededGenerator>

  init(seed: UInt64) {
    attention = RandomAttention(seed: seed)
    random = RandomConfigs(generator: SeededGenerator(seed: seed &+ 1_000_000))
    naming = RandomConfigs(generator: SeededGenerator(seed: seed &+ 2_000_000))
  }

  mutating func day() -> AttentionDay {
    let day = attention.day()
    // The days are 6 and 7 January, and with the time in Tokyo 8 January is near.
    let versions = ["2026-01-01", "2026-01-07", "2026-01-06", "2026-01-07"].enumerated().map { number, start in
      version(number + 1, document(), from: start, undone: random.chance(10))
    }
    return AttentionDay(
      observations: (day.observations + longRuns()).flatMap { titled($0) }, appRuns: day.appRuns,
      corrections: day.corrections,
      config: ConfigHistory(versions: versions), now: day.now)
  }

  mutating func shuffled(_ day: AttentionDay) -> AttentionDay { attention.shuffled(day) }
  mutating func range() -> TimeRange { attention.range() }

  /// Every session has a title of its own.
  static func title(of sessionID: String) -> String { "Title of \(sessionID)" }

  /// Many are first seen without a title and get it later, some of them in a way that does not say when.
  private mutating func titled(_ observation: Observation) -> [Observation] {
    guard case .sessionSeen(let facts) = observation.data, let sessionID = observation.sessionID else {
      return [observation]
    }
    let seen = { (id: String, at: Int64, title: String?, createdAt: Int64?) in
      Observation(
        id: id, source: observation.source, at: at, sessionID: sessionID,
        data: .sessionSeen(
          SessionFacts(
            directory: facts.directory, projectID: facts.projectID, parentID: facts.parentID, title: title,
            createdAt: createdAt)))
    }
    let title = Self.title(of: sessionID)
    guard naming.chance(70) else { return [seen(observation.id, observation.at, title, nil)] }
    let named = observation.at + Int64(naming.integer(0...300)) * RandomAttention.slot
    let first = seen(observation.id, observation.at, nil, naming.chance(80) ? observation.at : nil)
    if naming.chance(30) { return [first, seen("named-\(observation.id)", named, title, observation.at)] }
    let name = Observation(
      id: "named-\(observation.id)", source: observation.source, at: named, sessionID: sessionID,
      data: .sessionSeen(SessionFacts(title: title)))
    return [first, name]
  }

  /// Runs of 20 to 60 minutes at the same time as others, some after midnight, so that several projects share it.
  private mutating func longRuns() -> [Observation] {
    ["/work/a", "/work/a/site", "/work/b"].enumerated().flatMap { number, folder -> [Observation] in
      guard random.chance(60) else { return [] }
      let session = "ses-long-\(number)"
      let start = RandomAttention.whole.start + Int64(random.integer(0...400)) * RandomAttention.slot
      let end = start + Int64(random.integer(120...360)) * RandomAttention.slot
      let facts: [(Int64, ObservationData)] = [
        (start, .sessionSeen(SessionFacts(directory: folder))), (start, .runStarted),
        (end, .runEnded(outcome: .succeeded)),
      ]
      return facts.enumerated().map { place, fact in
        Observation(
          id: "long-\(number)-\(place)", source: .server, at: fact.0, sessionID: session, data: fact.1)
      }
    }
  }

  /// Client A often has every folder, and pins and corrections give some of its turns to the others.
  private mutating func document() -> ConfigDocument {
    let isShared = random.chance(60)
    let own = ConfigFolder(path: "/work/b", projectID: random.chance(70) ? "app" : nil)
    let folders = [
      "client-a": [
        ConfigFolder(path: "/work/a", projectID: nil), ConfigFolder(path: "/work/a/site", projectID: "website"),
      ]
        + (isShared ? [own] : []),
      "client-b": isShared ? [] : [own],
      "client-c": random.chance(80) ? [ConfigFolder(path: "/elsewhere", projectID: nil)] : [],
    ]
    let clients = ["client-a", "client-b", "client-c"].map { id in
      ConfigClient(
        id: id, name: id, archived: false, terms: terms(ownWaitLimit: id != "client-c"),
        projects: ["website", "app"].map { ConfigProject(id: $0, name: $0, archived: false) },
        folders: folders[id] ?? [], sites: [], apps: [])
    }
    let settings = random.settings()
    return ConfigDocument(
      settings: GlobalSettings(
        idleAfterSeconds: random.integer(12...30) * 10, attendedWaitLimitSeconds: random.integer(0...90) * 10,
        readingSecondsPer1000Tokens: random.integer(0...40) * 10, readingLimitSeconds: random.integer(0...90) * 10,
        agentRunLimitSeconds: 7200, roundingStepMinutes: settings.roundingStepMinutes,
        roundingMode: settings.roundingMode),
      clients: clients, ignoredFolders: ["/work/a/play"], sharedFolders: [],
      ignoredSites: [], ignoredApps: [], capture: .defaults)
  }

  private mutating func terms(ownWaitLimit: Bool) -> BillingTerms {
    let terms = random.terms()
    let currency = ["EUR", "USD", "JPY", "KWD"][random.integer(0...3)]
    let hasRate = random.chance(80)
    let step = [6, 15, random.integer(1...60)][random.integer(0...2)]
    return BillingTerms(
      rate: hasRate ? rate(currency) : nil, agentBilled: random.chance(75),
      agentRate: hasRate && random.chance(50) ? rate(currency) : nil, agentGrouping: terms.agentGrouping,
      attendedWaitBilled: random.chance(75),
      attendedWaitLimitSeconds: ownWaitLimit && random.chance(50) ? random.integer(0...90) * 10 : nil,
      roundingStepMinutes: random.chance(50) ? step : nil, roundingMode: terms.roundingMode)
  }

  /// Up to 999.9999, and often a value whose quarters are halves of a cent.
  private mutating func rate(_ currency: String) -> Rate {
    let tenThousandths = random.chance(30) ? random.integer(0...5000) * 200 : random.integer(0...9_999_999)
    return Rate(perHour: Decimal(tenThousandths) / 10_000, currency: currency)
  }
}
