import Foundation
import GRDB
import TrackerCore

public struct CalculationLoader: CalculationLoading {
  private let database: TrackerDatabase

  public init(database: TrackerDatabase) {
    self.database = database
  }

  public var changes: AsyncStream<Void> { database.changes }

  public func calculationInput(range: TimeRange, now: Int64, config: ConfigHistory?) throws -> CalculationInput {
    if let config {
      let margin = Self.margin(config)
      let rows = try database.queue.read { try StoredRows(for: range, now: now, margin: margin, in: $0) }
      return try rows.input(range: range, now: now, config: config)
    }
    // Reading the documents takes long, so the database is free meanwhile. All that is given is of one moment: when
    // the versions changed in between, everything is read again.
    var versions = try database.queue.read(StoredVersion.all)
    while true {
      let config = try versions.history()
      let margin = Self.margin(config)
      let (rows, current) = try database.queue.read { db in
        (try StoredRows(for: range, now: now, margin: margin, in: db), try StoredVersion.all(in: db))
      }
      if current == versions { return try rows.input(range: range, now: now, config: config) }
      versions = current
    }
  }

  private static func margin(_ config: ConfigHistory) -> Int64 {
    Int64(Calculation.marginSeconds(config: config)) * 1000
  }
}

/// What a calculation needs beside the configuration, with the observations as text, because reading them takes most of
/// the time and needs no database.
private struct StoredRows {
  let observations: [String]
  let imports: [ImportRecord]
  let appRuns: [AppRun]
  let corrections: [Correction]

  init(for range: TimeRange, now: Int64, margin: Int64, in db: Database) throws {
    imports = try ImportStore.all(in: db)
    corrections = try CorrectionStore.all(in: db)
    var needed = try NeededObservations(imports: imports, in: db)
    try needed.add(for: range, margin: margin)
    // The result also tells what the owner is on now, whatever the range.
    if now <= range.start || now > range.end {
      try needed.add(for: TimeRange(start: now - 1, end: now), margin: margin)
    }
    observations = try needed.texts()
    // The one that started last is the only one that can still be running, so it always tells about the others. A pin
    // or a lock ends with the first of the running times it started in, so all of those are needed.
    appRuns = try Row.fetchAll(
      db,
      sql: """
        SELECT started_at, last_alive_at, stopped_at FROM tracker_run
        WHERE (started_at < ? AND COALESCE(stopped_at, last_alive_at) >= ?)
          OR started_at = (SELECT MAX(started_at) FROM tracker_run)
          OR EXISTS (
            SELECT 1 FROM json_each(?)
            WHERE started_at <= value AND COALESCE(stopped_at, last_alive_at) >= value
          )
        ORDER BY started_at, rowid
        """,
      arguments: [needed.end, needed.start, try needed.earlierStarts.json]
    ).map { AppRun(startedAt: $0["started_at"], lastAliveAt: $0["last_alive_at"], stoppedAt: $0["stopped_at"]) }
  }

  func input(range: TimeRange, now: Int64, config: ConfigHistory) throws -> CalculationInput {
    let text = "[" + observations.joined(separator: ",") + "]"
    return CalculationInput(
      observations: try JSONDecoder().decode([Observation].self, from: Data(text.utf8)), imports: imports,
      appRuns: appRuns, corrections: corrections, config: config, range: range, now: now)
  }
}

/// Finds the observations that can change the result for a range. A row too many changes nothing as long as those
/// between it and the range that say something else are there too.
private struct NeededObservations {
  /// An observation as its own type reads it, which refuses a session that is null.
  private static let text: SQL = """
    json_patch(
      json_object('id', id, 'source', source, 'kind', kind, 'at', at, 'data', json(data)),
      json_object('sessionID', session_id))
    """

  private let db: Database
  private let imports: [ImportRecord]
  /// The parent and the children of each session.
  private let relatives: [String: Set<String>]
  private var rowIDs: Set<Int64> = []
  /// Everything found lies between these, but for a few rows that only tell the state at the start or after the end.
  private(set) var start = Int64.max
  private(set) var end = Int64.min
  /// When the pins and locks before that started that can still be on.
  private(set) var earlierStarts: Set<Int64> = []

  init(imports: [ImportRecord], in db: Database) throws {
    self.db = db
    self.imports = imports
    let links = try SQLRequest<Row>(
      literal: """
        SELECT DISTINCT session_id AS child, json_extract(data, '$.parentID') AS parent FROM observation
        WHERE kind = \(ObservationKind.sessionSeen.rawValue) AND parent IS NOT NULL
        """
    ).fetchAll(db)
    relatives = links.reduce(into: [:]) { relatives, link in
      let (child, parent): (String, String) = (link["child"], link["parent"])
      relatives[child, default: []].insert(parent)
      relatives[parent, default: []].insert(child)
    }
  }

  /// In order.
  func texts() throws -> [String] {
    try SQLRequest<String>(
      literal: """
        SELECT \(Self.text) FROM observation WHERE rowid IN \(try Self.list(rowIDs)) ORDER BY at, id
        """
    ).fetchAll(db)
  }

  mutating func add(for range: TimeRange, margin: Int64) throws {
    // No observation is before 1970, and the ends of all of time have nothing beyond them.
    let window = TimeRange(
      start: max(range.start, 0) - margin, end: min(range.end, Int64.max - margin) + margin)
    let inside: SQL = "at >= \(window.start) AND at < \(window.end)"
    try add(inside)

    let families = try families(active(in: window))
    let isInFamily: SQL = "session_id IN \(try Self.list(families))"
    try add("\(isInFamily) AND at < \(window.start)")
    try add("\(isInFamily) AND \(Self.isOf(.sessionSeen, .sessionRemoved))")
    try add("\(isInFamily) AND at >= \(window.end) AND \(Self.isOf(.ownerAnswered))")
    for session in families {
      // The start of its first turn.
      try addThroughFirst("session_id = \(session)") { _ in true }
      // The end of a run that is open.
      let ofRun = Self.isOf(.runStarted, .runAlive, .runEnded)
      try addThroughFirst("session_id = \(session) AND at >= \(window.end) AND \(ofRun)") { $0.data != .runAlive }
    }

    let first = try Int64.fetchOne(db, SQLRequest(literal: "SELECT MIN(at) FROM observation WHERE \(isInFamily)"))
    let earliest = min(first ?? window.start, window.start)
    try addState(from: earliest, to: window)
    try addTerminals(from: window.start - margin, to: window)
    try add(Self.isOf(.timezoneChanged))
    start = min(start, earliest)
    end = max(end, window.end)
  }

  // MARK: Sessions

  /// The sessions with an observation in the window, or with a run across all of it.
  private func active(in window: TimeRange) throws -> Set<String> {
    let inside = try SQLRequest<String>(
      literal: """
        SELECT DISTINCT session_id FROM observation
        WHERE at >= \(window.start) AND at < \(window.end) AND session_id IS NOT NULL
        """
    ).fetchSet(db)
    let last = try Int64.fetchOne(db, sql: "SELECT MAX(at) FROM observation")
    guard let last, last >= window.end else { return inside }
    // An import can replace the end that was recorded live, so the ends of a session it names decide nothing here.
    let across = try SQLRequest<String>(
      literal: """
        SELECT DISTINCT session_id FROM observation AS started
        WHERE \(Self.isOf(.runStarted)) AND at < \(window.start)
          AND EXISTS (
            SELECT 1 FROM observation
            WHERE session_id = started.session_id AND at >= \(window.end) AND \(Self.isOf(.runAlive, .runEnded))
          )
          AND (
            session_id IN (SELECT session_id FROM import_session)
            OR NOT EXISTS (
              SELECT 1 FROM observation
              WHERE session_id = started.session_id AND at > started.at AND at < \(window.start)
                AND \(Self.isOf(.runEnded))
            )
          )
        """
    ).fetchSet(db)
    return inside.union(across)
  }

  private func families(_ sessions: Set<String>) -> Set<String> {
    var found = sessions
    var next = Array(sessions)
    while let session = next.popLast() {
      for relative in relatives[session] ?? [] where found.insert(relative).inserted { next.append(relative) }
    }
    return found
  }

  // MARK: The Mac and the owner

  /// Pins, locks and sleeps. The client of a turn depends on the pin that was on when it started, and the limit
  /// of a run on the sleep in it, so they are needed since the earliest turn and run.
  private mutating func addState(from earliest: Int64, to window: TimeRange) throws {
    let sinceEarliest: [ObservationKind] = [.pinStarted, .pinEnded, .screenLocked, .systemSlept, .systemWoke]
    for kind in sinceEarliest {
      try add("\(Self.isOf(kind)) AND at >= \(earliest) AND at < \(window.start)")
      try addLast("\(Self.isOf(kind)) AND at < \(earliest)")
    }
    // An unlock ends every lock before it. Of those since the last one, an earlier lock can end after a later one,
    // because each ends with its own running time.
    let locks: SQL = """
      \(Self.isOf(.screenLocked)) AND at < \(earliest) AND at >= COALESCE(
        (SELECT MAX(at) FROM observation WHERE \(Self.isOf(.screenUnlocked)) AND at < \(window.start)), 0)
      """
    try add(locks)
    earlierStarts.formUnion(try SQLRequest<Int64>(literal: "SELECT at FROM observation WHERE \(locks)").fetchSet(db))
    try recordStart(of: "\(Self.isOf(.pinStarted)) AND at < \(earliest)")
    try addLast("\(Self.isOf(.screenUnlocked)) AND at < \(window.start)")
    let isEarlierWindow: SQL = "\(Self.isOf(.windowFront)) AND at < \(window.start)"
    try addLast(isEarlierWindow)
    try recordStart(of: isEarlierWindow)
    try addFirst("\(Self.isOf(.systemSlept, .systemWoke)) AND at >= \(window.end)")
    try addFirst("\(Self.isOf(.screenLocked, .screenUnlocked)) AND at >= \(window.end)")
    // Where a sleep ends whose wake was lost.
    let isPresence: SQL = "source = \(ObservationSource.presence.rawValue)"
    try insert(
      """
      SELECT (
        SELECT rowid FROM observation
        WHERE \(isPresence) AND at >= slept.at AND (at, id) > (slept.at, slept.id) ORDER BY at, id LIMIT 1
      )
      FROM observation AS slept
      WHERE \(Self.isOf(.systemSlept)) AND at < \(window.end) AND at >= COALESCE(
        (SELECT MAX(at) FROM observation WHERE \(Self.isOf(.systemSlept)) AND at < \(earliest)), \(earliest))
      """)
  }

  /// What the terminals said since `earliest`, and the change that put the session of each in front before that.
  ///
  /// A loss of focus has no end, so it takes every owner action before it out of front until its terminal speaks again.
  /// It matters as far back as the earliest action that reaches the range: one that is in front for the wait and the
  /// idle limit, with an attended wait of the wait limit after it. Two margins are longer than that. A loss before the
  /// action does nothing to it, and what a terminal has in front ends by itself, long before the range.
  private mutating func addTerminals(from earliest: Int64, to window: TimeRange) throws {
    let instance: SQL = "json_extract(data, '$.instanceID')"
    let isOfTerminal = Self.isOf(.viewChanged, .viewAlive, .viewClosed)
    try add("\(isOfTerminal) AND at >= \(earliest) AND at < \(window.start)")
    try insert(
      """
      SELECT rowid FROM (
        SELECT rowid, ROW_NUMBER() OVER (PARTITION BY \(instance) ORDER BY at DESC, id DESC) AS place
        FROM observation
        WHERE \(Self.isOf(.viewChanged)) AND at < \(earliest) AND \(instance) IN (
          SELECT \(instance) FROM observation
          WHERE \(isOfTerminal) AND at >= \(earliest) AND at < \(window.end)
        )
      ) WHERE place = 1
      """)
  }

  // MARK: Rows

  private static func isOf(_ kinds: ObservationKind...) -> SQL { "kind IN \(kinds.map(\.rawValue))" }

  private static func list(_ values: Set<some Encodable>) throws -> SQL {
    "(SELECT value FROM json_each(\(try values.json)))"
  }

  private mutating func insert(_ select: SQL) throws {
    for rowID in try SQLRequest<Int64?>(literal: select, cached: true).fetchAll(db) {
      if let rowID { rowIDs.insert(rowID) }
    }
  }

  private mutating func add(_ condition: SQL) throws {
    try insert("SELECT rowid FROM observation WHERE \(condition)")
  }

  private mutating func addFirst(_ condition: SQL) throws {
    try insert("SELECT rowid FROM observation WHERE \(condition) ORDER BY at, id LIMIT 1")
  }

  private mutating func addLast(_ condition: SQL) throws {
    try insert("SELECT rowid FROM observation WHERE \(condition) ORDER BY at DESC, id DESC LIMIT 1")
  }

  private mutating func recordStart(of condition: SQL) throws {
    let at = try Int64.fetchOne(db, SQLRequest(literal: "SELECT MAX(at) FROM observation WHERE \(condition)"))
    if let at { earlierStarts.insert(at) }
  }

  /// Through the first that matches and that no import replaces.
  private mutating func addThroughFirst(_ condition: SQL, where matches: (Observation) -> Bool) throws {
    let rows = try SQLRequest<Row>(
      literal: "SELECT rowid, \(Self.text) AS text FROM observation WHERE \(condition) ORDER BY at, id", cached: true
    ).fetchCursor(db)
    while let row = try rows.next() {
      rowIDs.insert(row["rowid"])
      let text: String = row["text"]
      let observation = try JSONDecoder().decode(Observation.self, from: Data(text.utf8))
      if matches(observation), !Facts.effective(observations: [observation], imports: imports).isEmpty { return }
    }
  }
}

extension Set where Element: Encodable {
  /// For `json_each`: all as one argument, because a statement takes only so many.
  fileprivate var json: String {
    get throws { String(decoding: try JSONEncoder().encode(self), as: UTF8.self) }
  }
}
