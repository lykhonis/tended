import GRDB
import TrackerCore

public enum CorrectionStoreError: Error, Equatable {
  case unknownCorrection(id: String)
  case alreadyReverted(id: String)
}

public struct CorrectionStore: CorrectionStoring {
  private let queue: DatabaseQueue

  public init(database: TrackerDatabase) {
    queue = database.queue
  }

  public func add(_ correction: Correction) throws {
    try queue.write { db in
      try Self.insert(correction, in: db)
    }
  }

  public func add(
    _ correction: Correction, ifStoredAre known: [Correction], under config: ConfigHistory
  ) throws -> CorrectionAddResult {
    // Reading the documents takes long, so the database is free meanwhile.
    let versions = try queue.read(StoredVersion.all)
    let isSameConfig = try versions.history() == config
    return try queue.write { db in
      let stored = try Self.all(in: db)
      if stored.contains(correction) { return .added }
      guard stored == known else { return .correctionsChanged }
      guard isSameConfig, try StoredVersion.all(in: db) == versions else { return .configChanged }
      try Self.insert(correction, in: db)
      return .added
    }
  }

  private static func insert(_ correction: Correction, in db: Database) throws {
    try db.execute(
      sql: """
        INSERT INTO correction
          (id, kind, session_id, start_at, end_at, client_id, project_id, created_at, reverted_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
      arguments: [
        correction.id, correction.kind.rawValue, correction.sessionID, correction.startAt, correction.endAt,
        correction.clientID, correction.projectID, correction.createdAt, correction.revertedAt,
      ])
  }

  public func revert(correctionID: String, at: Int64) throws {
    try queue.write { db in
      try db.execute(
        sql: "UPDATE correction SET reverted_at = ? WHERE id = ? AND reverted_at IS NULL",
        arguments: [at, correctionID])
      guard db.changesCount == 0 else { return }
      let isKnown = try Bool.fetchOne(
        db, sql: "SELECT EXISTS (SELECT 1 FROM correction WHERE id = ?)", arguments: [correctionID])
      throw isKnown == true
        ? CorrectionStoreError.alreadyReverted(id: correctionID) : .unknownCorrection(id: correctionID)
    }
  }

  public func corrections() throws -> [Correction] {
    try queue.read(Self.all)
  }

  static func all(in db: Database) throws -> [Correction] {
    try Row.fetchAll(db, sql: "SELECT * FROM correction ORDER BY created_at, id").map { row in
      let id: String = row["id"]
      guard let kind = CorrectionKind(rawValue: row["kind"]) else {
        throw DecodingError.dataCorrupted(
          .init(codingPath: [], debugDescription: "Unknown kind of the correction \(id)"))
      }
      return Correction(
        id: id, kind: kind, sessionID: row["session_id"], startAt: row["start_at"], endAt: row["end_at"],
        clientID: row["client_id"], projectID: row["project_id"], createdAt: row["created_at"],
        revertedAt: row["reverted_at"])
    }
  }
}
