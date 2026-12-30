import Foundation
import TrackerCollect
import TrackerCore
import TrackerStore

/// 5 January 2026, in milliseconds since 1970 in UTC.
func time(_ hour: Int64, _ minute: Int64 = 0, _ second: Int64 = 0, _ millisecond: Int64 = 0) -> Int64 {
  1_767_571_200_000 + ((hour * 60 + minute) * 60 + second) * 1000 + millisecond
}

/// A database in a temporary folder of its own, removed with this value.
final class HistoryBench: Sendable {
  static let range = TimeRange(start: time(9), end: time(17))
  static let importedAt = time(30)

  let observations: ObservationStore
  let imports: ImportStore
  private let root: URL

  init() throws {
    root = FileManager.default.temporaryDirectory.appending(path: "tracker-history-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let database = try TrackerDatabase(path: root.appending(path: "tracker.sqlite").path(percentEncoded: false))
    observations = ObservationStore(database: database)
    imports = ImportStore(database: database)
  }

  deinit {
    try? FileManager.default.removeItem(at: root)
  }

  func importer(
    _ opencode: any OpencodeRunning, observations: (any ObservationStoring)? = nil,
    imports: (any ImportStoring)? = nil, pace: Int64 = 700, now: @escaping @Sendable () -> Int64 = { importedAt }
  ) -> HistoryImporter {
    HistoryImporter(
      opencode: opencode, observations: observations ?? self.observations, imports: imports ?? self.imports,
      pace: pace, now: now)
  }

  @discardableResult
  func run(
    _ opencode: any OpencodeRunning, _ range: TimeRange = range, now: Int64 = importedAt
  ) async throws -> ImportSummary {
    try await importer(opencode, now: { now }).run(range: range)
  }

  func stored(_ session: String? = nil, _ kind: ObservationKind? = nil) throws -> [Observation] {
    try observations.observations(
      ObservationQuery(kinds: kind.map { [$0.rawValue] }, sessionIDs: session.map { [$0] }))
  }

  /// What a calculation goes by.
  func effective(_ session: String? = nil, _ kind: ObservationKind? = nil) throws -> [Observation] {
    Facts.effective(observations: try stored(session, kind), imports: try imports.imports())
  }

  /// When the agent worked in the session, as a calculation has it, without gaps of no length.
  func agentTime(_ session: String) throws -> [TimeRange] {
    let day = TimeRange(start: time(-24), end: time(72))
    let input = CalculationInput(
      observations: try stored(), imports: try imports.imports(), appRuns: [], corrections: [],
      config: ConfigHistory(versions: []), range: day, now: day.end)
    return Calculation.run(input).agentRuns.filter { $0.sessionID == session }.map(\.range)
      .reduce(into: []) { joined, piece in
        if let last = joined.last, last.end >= piece.start {
          joined[joined.count - 1] = TimeRange(start: last.start, end: max(last.end, piece.end))
        } else {
          joined.append(piece)
        }
      }
  }

  func record(_ live: Observation...) throws { try record(live) }

  func record(_ live: [Observation]) throws {
    _ = try observations.insert(live, receivedAt: Self.importedAt)
  }
}

/// What the plugin records.
enum Live {
  static func fact(_ id: String, _ data: ObservationData, _ session: String, _ at: Int64) -> Observation {
    Observation(id: "evt_\(id)", source: .server, at: at, sessionID: session, data: data)
  }

  static func prompt(_ message: String, _ session: String, _ at: Int64, automation: Bool = false) -> Observation {
    fact("prompt_\(message)", .promptSent(messageID: message, automation: automation), session, at)
  }

  static func run(_ id: String, _ session: String, from start: Int64, to end: Int64) -> [Observation] {
    let signs = stride(from: start + 60_000, to: end, by: 60_000).map { at in
      fact("alive_\(id)_\(at)", .runAlive, session, at)
    }
    return [fact("start_\(id)", .runStarted, session, start)] + signs
      + [fact("end_\(id)", .runEnded(outcome: .succeeded), session, end)]
  }

  /// A run opencode died in. `lastSign` is a full minute after the start.
  static func runWithoutEnd(_ id: String, _ session: String, from start: Int64, lastSign: Int64) -> [Observation] {
    run(id, session, from: start, to: lastSign + 1).dropLast()
  }
}

struct Stop: Error {}

/// The real stores, with a way to stop before or after they did their work.
struct StoppingStores: ObservationStoring, ImportStoring {
  enum Moment: CaseIterable { case beforeInsert, afterInsert, beforeRecord, afterRecord }

  let bench: HistoryBench
  let step: @Sendable (Moment) throws -> Void

  func insert(_ observations: [Observation], receivedAt: Int64) throws -> Int {
    try step(.beforeInsert)
    let count = try bench.observations.insert(observations, receivedAt: receivedAt)
    try step(.afterInsert)
    return count
  }

  func recordImport(range: TimeRange, sessionIDs: Set<String>, at: Int64) throws {
    try step(.beforeRecord)
    try bench.imports.recordImport(range: range, sessionIDs: sessionIDs, at: at)
    try step(.afterRecord)
  }

  func imports() throws -> [ImportRecord] { try bench.imports.imports() }
  func store(_ batch: SpoolBatch) throws -> Int { try bench.observations.store(batch) }
  func observations(_ query: ObservationQuery) throws -> [Observation] { try bench.observations.observations(query) }
  func spoolPosition(file: String) throws -> Int64? { try bench.observations.spoolPosition(file: file) }
  func spoolFiles() throws -> Set<String> { try bench.observations.spoolFiles() }
  func forgetSpoolFile(_ file: String) throws { try bench.observations.forgetSpoolFile(file) }
  func ingestHealth() throws -> IngestHealth { try bench.observations.ingestHealth() }
}
