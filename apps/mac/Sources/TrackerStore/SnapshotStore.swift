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

  public func saveSnapshot(
    clientID: String, startDay: LocalDay, endDay: LocalDay, lines: [ReportLine], at: Int64
  ) throws {
    try NoSuchDay.check(startDay, endDay)
    let text = String(decoding: try JSONEncoder.stored.encode(lines), as: UTF8.self)
    // A saved report is never corrected. JSONEncoder writes a decimal that is no number as NaN, which is no JSON.
    guard try Self.lines(from: text) == lines else { throw SnapshotStoreError.linesNotReadableAgain }
    try queue.write { db in
      try db.execute(
        sql: """
          INSERT INTO report_snapshot (id, client_id, start_day, end_day, lines, created_at) VALUES (?, ?, ?, ?, ?, ?)
          """,
        arguments: [UUID().uuidString, clientID, startDay, endDay, text, at])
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
    return try rows.map { row in
      ReportSnapshot(
        id: row["id"], clientID: row["client_id"], startDay: row["start_day"], endDay: row["end_day"],
        lines: try Self.lines(from: row["lines"]), createdAt: row["created_at"])
    }
  }

  private static func lines(from text: String) throws -> [ReportLine] {
    try JSONDecoder().decode([ReportLine].self, from: Data(text.utf8))
  }
}
