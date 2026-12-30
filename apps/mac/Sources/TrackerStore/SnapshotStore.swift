import Foundation
import GRDB
import TrackerCore

public enum SnapshotStoreError: Error, Equatable {
  /// The lines would not come back as they are, so they were not saved.
  case linesNotReadableAgain
}

public struct SnapshotStore: SnapshotStoring {
  private let queue: DatabaseQueue

  public init(database: TrackerDatabase) {
    queue = database.queue
  }

  public func saveSnapshot(_ snapshot: ReportSnapshot) throws {
    try NoSuchDay.check(snapshot.startDay, snapshot.endDay)
    let text = String(decoding: try JSONEncoder.stored.encode(snapshot.lines), as: UTF8.self)
    // JSONEncoder writes a decimal that is no number as NaN, which is no JSON.
    guard try Self.lines(from: text) == snapshot.lines else { throw SnapshotStoreError.linesNotReadableAgain }
    try queue.write { db in
      let row = try Row.fetchOne(db, sql: "SELECT * FROM report_snapshot WHERE id = ?", arguments: [snapshot.id])
      if let stored = try row.map(Self.snapshot) {
        guard stored.hasSameContent(as: snapshot) else { throw SnapshotSaveError.otherContent(id: snapshot.id) }
        return
      }
      try db.execute(
        sql: """
          INSERT INTO report_snapshot (id, client_id, start_day, end_day, lines, created_at) VALUES (?, ?, ?, ?, ?, ?)
          """,
        arguments: [
          snapshot.id, snapshot.clientID, snapshot.startDay, snapshot.endDay, text, snapshot.createdAt,
        ])
    }
  }

  public func snapshots(
    clientID: String, overlapping days: (start: LocalDay, end: LocalDay)
  ) throws -> [ReportSnapshot] {
    let rows = try queue.read { db in
      try Row.fetchAll(
        db,
        sql: "SELECT * FROM report_snapshot WHERE client_id = ? AND start_day <= ? AND end_day >= ? ORDER BY rowid",
        arguments: [clientID, days.end, days.start])
    }
    return try rows.map(Self.snapshot)
  }

  private static func snapshot(from row: Row) throws -> ReportSnapshot {
    ReportSnapshot(
      id: row["id"], clientID: row["client_id"], startDay: row["start_day"], endDay: row["end_day"],
      lines: try lines(from: row["lines"]), createdAt: row["created_at"])
  }

  private static func lines(from text: String) throws -> [ReportLine] {
    try JSONDecoder().decode([ReportLine].self, from: Data(text.utf8))
  }
}
