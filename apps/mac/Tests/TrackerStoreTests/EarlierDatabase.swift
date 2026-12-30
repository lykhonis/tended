import Foundation
import TrackerCore
import TrackerStore

/// A database file as the app left it before the migration `first-usable-version`.
struct EarlierDatabase {
  static let tables = ["observation", "tracker_run", "spool_position", "ingest_issue"]

  /// Every byte as SQLite stored it. Files with this schema exist, so it never changes.
  static let schema = [
    "CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY)",
    """
    CREATE TABLE observation (
      id          TEXT PRIMARY KEY,
      source      TEXT NOT NULL,
      kind        TEXT NOT NULL,
      at          INTEGER NOT NULL,
      session_id  TEXT,
      data        TEXT NOT NULL,
      received_at INTEGER NOT NULL
    ) STRICT
    """,
    "CREATE INDEX observation_at ON observation (at)",
    "CREATE INDEX observation_session ON observation (session_id, at)",
    """
    CREATE TABLE tracker_run (
      id            TEXT PRIMARY KEY,
      started_at    INTEGER NOT NULL,
      last_alive_at INTEGER NOT NULL,
      stopped_at    INTEGER
    ) STRICT
    """,
    """
    CREATE TABLE spool_position (
      file   TEXT PRIMARY KEY,
      offset INTEGER NOT NULL
    ) STRICT
    """,
    """
    CREATE TABLE ingest_issue (
      id     INTEGER PRIMARY KEY,
      file   TEXT NOT NULL,
      offset INTEGER NOT NULL,
      reason TEXT NOT NULL CHECK (
        reason IN ('damaged', 'notJSON', 'unsupportedVersion', 'unknownKind', 'wrongShape', 'oversized')
      ),
      at     INTEGER NOT NULL,
      UNIQUE (file, offset)
    ) STRICT
    """,
    """
    CREATE TRIGGER observation_update BEFORE UPDATE ON observation
    BEGIN SELECT RAISE(ABORT, 'an observation is never changed'); END
    """,
    """
    CREATE TRIGGER observation_delete BEFORE DELETE ON observation
    BEGIN SELECT RAISE(ABORT, 'an observation is never deleted'); END
    """,
    """
    CREATE TRIGGER observation_insert BEFORE INSERT ON observation
    WHEN EXISTS (SELECT 1 FROM observation WHERE id = NEW.id)
    BEGIN SELECT RAISE(IGNORE); END
    """,
    """
    CREATE TRIGGER observation_insert_rowid BEFORE INSERT ON observation
    WHEN NEW.rowid <> -1 AND EXISTS (SELECT 1 FROM observation WHERE rowid = NEW.rowid)
    BEGIN SELECT RAISE(ABORT, 'an observation is never replaced'); END
    """,
    """
    CREATE TRIGGER observation_rowid AFTER INSERT ON observation
    WHEN NEW.rowid < 1
    BEGIN SELECT RAISE(ABORT, 'an observation has a rowid from 1'); END
    """,
    """
    CREATE TRIGGER ingest_issue_update BEFORE UPDATE ON ingest_issue
    BEGIN SELECT RAISE(ABORT, 'an ingest issue is never changed'); END
    """,
    """
    CREATE TRIGGER ingest_issue_delete BEFORE DELETE ON ingest_issue
    BEGIN SELECT RAISE(ABORT, 'an ingest issue is never deleted'); END
    """,
    """
    CREATE TRIGGER ingest_issue_insert BEFORE INSERT ON ingest_issue
    WHEN EXISTS (SELECT 1 FROM ingest_issue WHERE id = NEW.id OR (file = NEW.file AND offset = NEW.offset))
    BEGIN SELECT RAISE(ABORT, 'an ingest issue is never replaced'); END
    """,
  ]

  /// Makes the file, with rows in each of its tables, and gives a connection to it.
  @discardableResult
  static func make(at path: String, observations: [Observation]? = nil) throws -> PlainConnection {
    let source = try TemporaryDatabase()
    let database = try source.open()
    let batch = Samples.batch(
      try observations ?? Samples.everyKind(), issues: [Samples.issue(offset: 40), Samples.issue(offset: 90)],
      position: 250)
    _ = try ObservationStore(database: database).store(batch)
    let runs = RunStore(database: database)
    try runs.stopRun(id: try runs.startRun(at: 1000), at: 2000)
    _ = try runs.startRun(at: 3000)

    try Data().write(to: URL(filePath: path))
    let plain = try PlainConnection(path: path)
    for statement in schema { try plain.execute(statement) }
    try plain.execute("INSERT INTO grdb_migrations VALUES ('recording')")
    try plain.execute("ATTACH '\(source.path)' AS source")
    for table in tables { try plain.execute("INSERT INTO main.\(table) SELECT * FROM source.\(table)") }
    try plain.execute("DETACH source")
    return plain
  }

  /// Every column of every row, by table. The copy of a database can number its rows anew.
  static func rows(_ plain: PlainConnection) throws -> [String: Set<[String?]>] {
    try Dictionary(uniqueKeysWithValues: tables.map { ($0, Set(try plain.dump($0))) })
  }
}
