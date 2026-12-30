import Foundation
import GRDB
import TrackerCore

public struct ImportStore: ImportStoring {
  private let queue: DatabaseQueue

  public init(database: TrackerDatabase) {
    queue = database.queue
  }

  public func recordImport(range: TimeRange, sessionIDs: Set<String>, at: Int64) throws {
    let id = UUID().uuidString
    try queue.write { db in
      try db.execute(
        sql: "INSERT INTO import_range (id, start_at, end_at, created_at) VALUES (?, ?, ?, ?)",
        arguments: [id, range.start, range.end, at])
      let insert = try db.makeStatement(sql: "INSERT INTO import_session (import_id, session_id) VALUES (?, ?)")
      for sessionID in sessionIDs.sorted() { try insert.execute(arguments: [id, sessionID]) }
    }
  }

  public func imports() throws -> [ImportRecord] {
    try queue.read(Self.all)
  }

  static func all(in db: Database) throws -> [ImportRecord] {
    let sessions = try Row.fetchAll(db, sql: "SELECT import_id, session_id FROM import_session")
    let byImport = sessions.reduce(into: [String: Set<String>]()) { byImport, row in
      byImport[row["import_id"], default: []].insert(row["session_id"])
    }
    return try Row.fetchAll(db, sql: "SELECT id, start_at, end_at FROM import_range ORDER BY rowid").map { row in
      ImportRecord(
        range: TimeRange(start: row["start_at"], end: row["end_at"]), sessionIDs: byImport[row["id"]] ?? [])
    }
  }
}
