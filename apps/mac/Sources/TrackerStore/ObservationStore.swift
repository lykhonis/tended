import Foundation
import GRDB
import TrackerCore

public struct ObservationStore: ObservationStoring {
  private let queue: DatabaseQueue

  public init(database: TrackerDatabase) {
    queue = database.queue
  }

  public func store(_ batch: SpoolBatch) throws -> Int {
    try queue.write { db in
      let stored = try Self.write(batch.observations, receivedAt: batch.receivedAt, to: db)
      for issue in batch.issues {
        try db.execute(
          sql: "INSERT INTO ingest_issue (file, offset, reason, at) VALUES (?, ?, ?, ?)",
          arguments: [issue.file, issue.offset, issue.reason.rawValue, issue.at])
      }
      try db.execute(
        sql: """
          INSERT INTO spool_position (file, offset) VALUES (?, ?)
          ON CONFLICT (file) DO UPDATE SET offset = excluded.offset
          """,
        arguments: [batch.file, batch.position])
      return stored
    }
  }

  public func insert(_ observations: [Observation], receivedAt: Int64) throws -> Int {
    try queue.write { try Self.write(observations, receivedAt: receivedAt, to: $0) }
  }

  public func observations(_ query: ObservationQuery) throws -> [Observation] {
    try queue.read { try Self.read(query, from: $0) }
  }

  public func spoolPosition(file: String) throws -> Int64? {
    try queue.read {
      try Int64.fetchOne($0, sql: "SELECT offset FROM spool_position WHERE file = ?", arguments: [file])
    }
  }

  public func spoolFiles() throws -> Set<String> {
    try queue.read { try String.fetchSet($0, sql: "SELECT file FROM spool_position") }
  }

  public func forgetSpoolFile(_ file: String) throws {
    try queue.write { try $0.execute(sql: "DELETE FROM spool_position WHERE file = ?", arguments: [file]) }
  }

  public func ingestHealth() throws -> IngestHealth {
    try queue.read { db in
      let issues = try Row.fetchAll(db, sql: "SELECT reason, COUNT(*) AS count FROM ingest_issue GROUP BY reason")
      let counts: [String: Int] = Dictionary(uniqueKeysWithValues: issues.map { ($0["reason"], $0["count"]) })

      var droppedLines = Dictionary(uniqueKeysWithValues: DropReason.allCases.map { ($0, 0) })
      for observation in try Self.read(ObservationQuery(kinds: [ObservationKind.spoolDropped.rawValue]), from: db) {
        guard case .spoolDropped(let count, let reason) = observation.data else { continue }
        droppedLines[reason, default: 0] += count
      }

      let activity = ObservationKind.allCases.filter(\.meansActivity).map(\.rawValue)
      return IngestHealth(
        issues: Dictionary(
          uniqueKeysWithValues: IngestIssueReason.allCases.map { ($0, counts[$0.rawValue, default: 0]) }),
        droppedLines: droppedLines,
        lastActivityAt: try Int64.fetchOne(
          db, Table("observation").filter(activity.contains(Column("kind"))).select(max(Column("at")))))
    }
  }

  // A trigger of the table ignores an observation whose identifier is stored already.
  private static func write(_ observations: [Observation], receivedAt: Int64, to db: Database) throws -> Int {
    for observation in observations { try observation.validate() }

    let encoder = JSONEncoder.stored
    let insert = try db.makeStatement(
      sql: """
        INSERT INTO observation (id, source, kind, at, session_id, data, received_at)
        VALUES (?, ?, ?, ?, ?, ?, ?)
        """)
    return try observations.reduce(0) { stored, observation in
      let data = String(decoding: try encoder.encode(observation.data), as: UTF8.self)
      try insert.execute(arguments: [
        observation.id, observation.source.rawValue, observation.kind, observation.at, observation.sessionID, data,
        receivedAt,
      ])
      return stored + db.changesCount
    }
  }

  private static func read(_ query: ObservationQuery, from db: Database) throws -> [Observation] {
    var request = Table("observation").order(Column("at"), Column("id"))
    if let range = query.range {
      request = request.filter(Column("at") >= range.start && Column("at") < range.end)
    }
    if let kinds = query.kinds {
      request = request.filter(kinds.contains(Column("kind")))
    }
    if let sessionIDs = query.sessionIDs {
      request = request.filter(sessionIDs.contains(Column("session_id")))
    }
    let decoder = JSONDecoder()
    return try request.fetchAll(db).map { try observation(from: $0, decoder: decoder) }
  }

  private static func observation(from row: Row, decoder: JSONDecoder) throws -> Observation {
    let id: String = row["id"]
    guard let source = ObservationSource(rawValue: row["source"]), let kind = ObservationKind(rawValue: row["kind"])
    else {
      throw DecodingError.dataCorrupted(
        .init(codingPath: [], debugDescription: "Unknown source or kind in the observation \(id)"))
    }
    let data: String = row["data"]
    return Observation(
      id: id, source: source, at: row["at"], sessionID: row["session_id"],
      data: try decoder.decode(ObservationData.self, from: Data(data.utf8), configuration: kind))
  }
}
