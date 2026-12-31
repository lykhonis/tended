import Foundation
import TrackerCollect
import TrackerCore
import TrackerStore

/// The database is not in a temporary folder. Imported rows can never be removed, so they go nowhere else.
struct RefusedDatabase: Error, Equatable {}

/// Imports the history of opencode into a new database and calculates it, with one client for each number.
struct HistoryEvaluation {
  private let database: TrackerDatabase
  private let opencode: any OpencodeRunning
  private let timeZone: String
  private let now: @Sendable () -> Int64

  /// `timeZone` is an identifier, and its days are the local days. `now` gives milliseconds since 1970 in UTC.
  init(
    databasePath: String, opencode: any OpencodeRunning, timeZone: String, now: @escaping @Sendable () -> Int64
  ) throws {
    guard let folder = StoragePlace.temporaryFolder(), StoragePlace.isInside(folder, path: databasePath) else {
      throw RefusedDatabase()
    }
    database = try TrackerDatabase(path: databasePath)
    self.opencode = opencode
    self.timeZone = timeZone
    self.now = now
  }

  /// The moments of these local days, both included; nil when there are none.
  static func range(from first: LocalDay, to last: LocalDay, timeZone: String) -> TimeRange? {
    let zones = ZoneHistory(changes: [ZoneChange(at: 0, identifier: timeZone)])
    guard let range = zones.range(from: first, to: last), range.start < range.end else { return nil }
    return range
  }

  /// `mapping` gives the number of the client by top-level session.
  func run(
    from first: LocalDay, to last: LocalDay, mapping: [String: Int], expected: ClientHours
  ) async throws -> Evaluation {
    guard let range = Self.range(from: first, to: last, timeZone: timeZone) else { throw NoSuchDays() }
    guard let zone = TimeZone(identifier: timeZone) else { throw UnknownTimeZone() }
    let store = ObservationStore(database: database)
    let summary = try await HistoryImporter(
      opencode: opencode, observations: store, imports: ImportStore(database: database), now: now
    ).run(range: range)
    let clients = Dictionary(uniqueKeysWithValues: Set(mapping.values).map { ("client-\($0)", $0) })
    try accept(clients, on: first, at: range.start, in: store)
    try assign(mapping)

    let input = try CalculationLoader(database: database).calculationInput(range: range, now: now(), config: nil)
    let result = Calculation.run(input)
    let zones = Facts.zones(observations: input.observations)
    let cells = result.clock.reduce(into: [ClientDay: Double]()) { cells, segment in
      guard let client = clients[segment.clientID] else { return }
      cells[ClientDay(day: zones.day(at: segment.range.start), client: client), default: 0] += segment.range.hours
    }
    let sessions = Facts.sessions(observations: input.observations)
    let mapped = Set(sessions.filter { mapping[$0.topLevelID] != nil }.map(\.id))
    let topLevel = Set(sessions.filter { $0.parentID == nil }.map(\.id))
    let kinds: [ObservationKind] = [.promptSent, .runStarted, .runEnded]
    let facts = try store.observations(ObservationQuery(range: range, kinds: Set(kinds.map(\.rawValue))))
    let prompts = facts.filter { $0.isOwnerPrompt(inTopLevelSession: $0.sessionID.map(topLevel.contains) ?? false) }
    let allInOpenRuns = PromptInOpenRun.all(in: facts)
    let inOpenRuns = allInOpenRuns.filter { mapped.contains($0.sessionID) }
    let spread = ActivitySpread(
      observations: input.observations, imports: input.imports, leavingOut: Set(allInOpenRuns.map(\.runStartID)),
      range: range, timeZone: zone, now: input.now)

    let (silent, unreadable) = try await afterSilence(inOpenRuns)

    return Evaluation(
      importedSessions: summary.sessionsStored, skippedSessions: summary.skipped, ownerPrompts: prompts.count,
      mappedOwnerPrompts: prompts.count { $0.sessionID.map(mapped.contains) ?? false },
      openRuns: OpenRuns(inOpenRuns, agentRuns: result.agentRuns),
      silentRuns: OpenRuns(silent, agentRuns: result.agentRuns), sessionsWithoutSteps: unreadable,
      time: Evaluation.Time(result.clock), spread: spread, calculated: ClientHours(cells: cells), expected: expected)
  }

  /// With the number of sessions whose steps cannot be read. Their prompts are left out.
  private func afterSilence(_ prompts: [PromptInOpenRun]) async throws -> ([PromptInOpenRun], unreadable: Int) {
    let history = OpencodeHistory(opencode: opencode)
    var found: [PromptInOpenRun] = []
    var unreadable = 0
    for (sessionID, prompts) in Dictionary(grouping: prompts, by: \.sessionID) {
      do {
        let steps: [AgentStep] = try await history.list(
          "session.message.list", ["sessionID=\(sessionID)", "type=assistant"])
        found += prompts.filter { $0.followsSilence(steps: steps.map(\.range)) }
      } catch {
        try Task.checkCancellation()
        unreadable += 1
      }
    }
    return (found, unreadable)
  }

  /// The database has no running time of the app, so nothing else tells its time zone.
  private func accept(
    _ clients: [String: Int], on day: LocalDay, at: Int64, in store: ObservationStore
  ) throws {
    let zone = Observation(
      id: "evaluation-timezone", source: .presence, at: at, sessionID: nil,
      data: .timezoneChanged(identifier: timeZone))
    _ = try store.insert([zone], receivedAt: now())
    let document = ConfigDocument(
      settings: .defaults,
      clients: clients.sorted { $0.value < $1.value }.map { id, number in
        ConfigClient(
          id: id, name: "Client \(number)", archived: false, terms: .defaults, projects: [], folders: [],
          sites: [], apps: [])
      }, ignoredFolders: [], sharedFolders: [], ignoredSites: [], ignoredApps: [], capture: .defaults)
    _ = try ConfigStore(database: database).appendConfigVersion(
      source: String(decoding: Config.encode(document), as: UTF8.self), document: document, origin: .app,
      acceptedAt: now(), acceptedDay: day, applyFrom: nil, fileSHA256: nil)
  }

  private func assign(_ mapping: [String: Int]) throws {
    let store = CorrectionStore(database: database)
    for (sessionID, client) in mapping {
      try store.add(
        Correction(
          id: "evaluation-\(sessionID)", kind: .assign, sessionID: sessionID, startAt: nil, endAt: nil,
          clientID: "client-\(client)", projectID: nil, createdAt: now(), revertedAt: nil))
    }
  }
}

struct NoSuchDays: Error {}

struct UnknownTimeZone: Error {}
