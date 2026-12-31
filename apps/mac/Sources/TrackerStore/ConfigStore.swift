import Foundation
import GRDB
import TrackerCore

public enum ConfigStoreError: Error, Equatable {
  case unknownVersion(Int)
}

public struct ConfigStore: ConfigStoring {
  private let queue: DatabaseQueue

  public init(database: TrackerDatabase) {
    queue = database.queue
  }

  public func appendConfigVersion(
    source: String, document: ConfigDocument, origin: ConfigOrigin, acceptedAt: Int64, acceptedDay: LocalDay,
    applyFrom: LocalDay?, fileSHA256: String?
  ) throws -> Int {
    try NoSuchDay.check(acceptedDay, applyFrom ?? acceptedDay)
    let document = String(decoding: Config.encode(document), as: UTF8.self)
    return try queue.write { db in
      try db.execute(
        sql: """
          INSERT INTO config_version (source, document, origin, accepted_at, accepted_day) VALUES (?, ?, ?, ?, ?)
          """,
        arguments: [source, document, origin.rawValue, acceptedAt, acceptedDay])
      let version = Int(db.lastInsertedRowID)
      if let applyFrom { try Self.append(.applyFrom, version: version, day: applyFrom, at: acceptedAt, to: db) }
      if let fileSHA256 { try Self.keep(fileSHA256, in: db) }
      return version
    }
  }

  public func appendConfigApplyFrom(version: Int, day: LocalDay, at: Int64) throws {
    try NoSuchDay.check(day)
    try queue.write { try Self.append(.applyFrom, version: version, day: day, at: at, to: $0) }
  }

  public func appendConfigUndo(
    versions: [Int], at: Int64, unlessBlocked blockers: @Sendable (ConfigReferences) -> [String]
  ) throws -> ConfigUndoOutcome {
    try queue.write { db in
      let found = blockers(try Self.references(in: db))
      guard found.isEmpty else { return .blocked(found) }
      for version in versions { try Self.append(.undo, version: version, day: nil, at: at, to: db) }
      return .stored
    }
  }

  public func configHistory() throws -> ConfigHistory {
    try queue.read(StoredVersion.all).history()
  }

  public func configSource(version: Int) throws -> String {
    let source = try queue.read {
      try String.fetchOne($0, sql: "SELECT source FROM config_version WHERE version = ?", arguments: [version])
    }
    guard let source else { throw ConfigStoreError.unknownVersion(version) }
    return source
  }

  public func configFileHash() throws -> String? {
    try queue.read { try String.fetchOne($0, sql: "SELECT sha256 FROM config_file") }
  }

  public func setConfigFileHash(_ sha256: String) throws {
    try queue.write { try Self.keep(sha256, in: $0) }
  }

  public func appendCaptureReview(version: Int, at: Int64) throws {
    try queue.write {
      try $0.execute(sql: "INSERT INTO capture_review (version, at) VALUES (?, ?)", arguments: [version, at])
    }
  }

  public func captureReviewedThrough() throws -> Int {
    try queue.read { try Int.fetchOne($0, sql: "SELECT max(version) FROM capture_review") } ?? 0
  }

  private static func references(in db: Database) throws -> ConfigReferences {
    let named = try Row.fetchAll(
      db,
      sql: """
        SELECT client_id AS client, project_id AS project FROM correction WHERE client_id IS NOT NULL
        UNION
        SELECT json_extract(data, '$.clientID'), json_extract(data, '$.projectID')
        FROM observation WHERE kind = ?
        UNION
        SELECT client_id, NULL FROM report_snapshot
        UNION
        SELECT json_extract(line.value, '$.clientID'), json_extract(line.value, '$.projectID')
        FROM report_snapshot, json_each(report_snapshot.lines) AS line
        """,
      arguments: [ObservationKind.pinStarted.rawValue]
    ).map { row -> (client: String, project: String?) in (row["client"], row["project"]) }
    return ConfigReferences(
      clientIDs: Set(named.map(\.client)),
      projectIDs: named.reduce(into: [:]) { projects, name in
        if let project = name.project { projects[name.client, default: []].insert(project) }
      })
  }

  private static func append(
    _ kind: ConfigActionKind, version: Int, day: LocalDay?, at: Int64, to db: Database
  ) throws {
    try db.execute(
      sql: "INSERT INTO config_action (version, kind, day, at) VALUES (?, ?, ?, ?)",
      arguments: [version, kind.stored, day, at])
  }

  private static func keep(_ sha256: String, in db: Database) throws {
    try db.execute(
      sql: "INSERT INTO config_file (id, sha256) VALUES (1, ?) ON CONFLICT (id) DO UPDATE SET sha256 = excluded.sha256",
      arguments: [sha256])
  }
}

/// A version as its row has it, with what its actions make of it. The document is read later, because that takes most
/// of the time and needs no database.
struct StoredVersion: Equatable {
  private let version: Int
  private let document: String
  private let origin: String
  private let acceptedAt: Int64
  private let appliesFrom: LocalDay
  private let undone: Bool

  /// The action stored last counts, whatever its time, because the clock of the computer can go back.
  static func all(in db: Database) throws -> [StoredVersion] {
    let actions = try Row.fetchAll(db, sql: "SELECT version, kind, day FROM config_action ORDER BY id")
    var days: [Int: LocalDay] = [:]
    var undone: Set<Int> = []
    for action in actions {
      let kind: String = action["kind"]
      if kind == ConfigActionKind.applyFrom.stored { days[action["version"]] = action["day"] }
      if kind == ConfigActionKind.undo.stored { undone.insert(action["version"]) }
    }
    let versions = try Row.fetchAll(
      db, sql: "SELECT version, document, origin, accepted_at, accepted_day FROM config_version ORDER BY version")
    return versions.map { row in
      let version: Int = row["version"]
      return StoredVersion(
        version: version, document: row["document"], origin: row["origin"], acceptedAt: row["accepted_at"],
        appliesFrom: days[version] ?? row["accepted_day"], undone: undone.contains(version))
    }
  }

  fileprivate func value() throws -> ConfigVersion {
    guard let origin = ConfigOrigin(rawValue: origin) else {
      throw DecodingError.dataCorrupted(
        .init(codingPath: [], debugDescription: "Unknown origin of the configuration version \(version)"))
    }
    return ConfigVersion(
      version: version, document: try Config.decode(Data(document.utf8)), origin: origin, acceptedAt: acceptedAt,
      appliesFrom: appliesFrom, undone: undone)
  }
}

extension [StoredVersion] {
  func history() throws -> ConfigHistory {
    ConfigHistory(versions: try map { try $0.value() })
  }
}

extension ConfigActionKind {
  fileprivate var stored: String {
    switch self {
    case .applyFrom: "apply_from"
    case .undo: "undo"
    }
  }
}
