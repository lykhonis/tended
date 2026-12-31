import Foundation
import TrackerCore
import TrackerStore

struct FirstUsableDatabase {
  static let addedTables = [
    "import_range", "import_session", "config_version", "config_action", "correction", "report_snapshot", "config_file",
  ]
  static let tables = EarlierDatabase.tables + addedTables
  static let schema = EarlierDatabase.schema + addedSchema

  /// Files with this schema exist, so it never changes.
  private static let addedSchema = [
    """
    CREATE TABLE import_range (
      id         TEXT PRIMARY KEY,
      start_at   INTEGER NOT NULL,
      end_at     INTEGER NOT NULL,
      created_at INTEGER NOT NULL
    ) STRICT
    """,
    """
    CREATE TABLE import_session (
      import_id  TEXT NOT NULL REFERENCES import_range (id),
      session_id TEXT NOT NULL,
      PRIMARY KEY (import_id, session_id)
    ) STRICT
    """,
    """
    CREATE TABLE config_version (
      version      INTEGER PRIMARY KEY,
      source       TEXT NOT NULL,
      document     TEXT NOT NULL,
      origin       TEXT NOT NULL CHECK (origin IN ('app', 'file')),
      accepted_at  INTEGER NOT NULL,
      accepted_day TEXT NOT NULL
    ) STRICT
    """,
    """
    CREATE TABLE config_action (
      id      INTEGER PRIMARY KEY,
      version INTEGER NOT NULL REFERENCES config_version (version),
      kind    TEXT NOT NULL CHECK (kind IN ('apply_from', 'undo')),
      day     TEXT,
      at      INTEGER NOT NULL,
      CHECK ((kind = 'apply_from') = (day IS NOT NULL))
    ) STRICT
    """,
    """
    CREATE TABLE correction (
      id          TEXT PRIMARY KEY,
      kind        TEXT NOT NULL CHECK (kind IN ('assign', 'exclude')),
      session_id  TEXT,
      start_at    INTEGER,
      end_at      INTEGER,
      client_id   TEXT,
      project_id  TEXT,
      created_at  INTEGER NOT NULL,
      reverted_at INTEGER,
      CHECK (session_id IS NOT NULL OR (start_at IS NOT NULL AND end_at IS NOT NULL)),
      CHECK ((start_at IS NULL) = (end_at IS NULL)),
      CHECK (kind = 'exclude' OR client_id IS NOT NULL)
    ) STRICT
    """,
    """
    CREATE TABLE report_snapshot (
      id         TEXT PRIMARY KEY,
      client_id  TEXT NOT NULL,
      start_day  TEXT NOT NULL,
      end_day    TEXT NOT NULL,
      lines      TEXT NOT NULL,
      created_at INTEGER NOT NULL
    ) STRICT
    """,
    """
    CREATE TABLE config_file (
      id     INTEGER PRIMARY KEY CHECK (id = 1),
      sha256 TEXT NOT NULL
    ) STRICT
    """,
    """
    CREATE TRIGGER import_range_update BEFORE UPDATE ON import_range
    BEGIN SELECT RAISE(ABORT, 'an import is never changed'); END
    """,
    """
    CREATE TRIGGER import_range_delete BEFORE DELETE ON import_range
    BEGIN SELECT RAISE(ABORT, 'an import is never deleted'); END
    """,
    """
    CREATE TRIGGER import_range_insert BEFORE INSERT ON import_range
    WHEN EXISTS (SELECT 1 FROM import_range WHERE id = NEW.id)
    BEGIN SELECT RAISE(ABORT, 'an import is never replaced'); END
    """,
    """
    CREATE TRIGGER import_range_insert_rowid BEFORE INSERT ON import_range
    WHEN NEW.rowid <> -1 AND EXISTS (SELECT 1 FROM import_range WHERE rowid = NEW.rowid)
    BEGIN SELECT RAISE(ABORT, 'an import is never replaced'); END
    """,
    """
    CREATE TRIGGER import_range_rowid AFTER INSERT ON import_range
    WHEN NEW.rowid < 1
    BEGIN SELECT RAISE(ABORT, 'an import has a rowid from 1'); END
    """,
    """
    CREATE TRIGGER import_session_update BEFORE UPDATE ON import_session
    BEGIN SELECT RAISE(ABORT, 'a session of an import is never changed'); END
    """,
    """
    CREATE TRIGGER import_session_delete BEFORE DELETE ON import_session
    BEGIN SELECT RAISE(ABORT, 'a session of an import is never deleted'); END
    """,
    """
    CREATE TRIGGER import_session_insert BEFORE INSERT ON import_session
    WHEN EXISTS (SELECT 1 FROM import_session WHERE import_id = NEW.import_id AND session_id = NEW.session_id)
    BEGIN SELECT RAISE(ABORT, 'a session of an import is never replaced'); END
    """,
    """
    CREATE TRIGGER import_session_insert_rowid BEFORE INSERT ON import_session
    WHEN NEW.rowid <> -1 AND EXISTS (SELECT 1 FROM import_session WHERE rowid = NEW.rowid)
    BEGIN SELECT RAISE(ABORT, 'a session of an import is never replaced'); END
    """,
    """
    CREATE TRIGGER import_session_rowid AFTER INSERT ON import_session
    WHEN NEW.rowid < 1
    BEGIN SELECT RAISE(ABORT, 'a session of an import has a rowid from 1'); END
    """,
    """
    CREATE TRIGGER config_version_update BEFORE UPDATE ON config_version
    BEGIN SELECT RAISE(ABORT, 'a configuration version is never changed'); END
    """,
    """
    CREATE TRIGGER config_version_delete BEFORE DELETE ON config_version
    BEGIN SELECT RAISE(ABORT, 'a configuration version is never deleted'); END
    """,
    """
    CREATE TRIGGER config_version_insert BEFORE INSERT ON config_version
    WHEN EXISTS (SELECT 1 FROM config_version WHERE version = NEW.version)
    BEGIN SELECT RAISE(ABORT, 'a configuration version is never replaced'); END
    """,
    """
    CREATE TRIGGER config_version_rowid AFTER INSERT ON config_version
    WHEN NEW.version < 1
    BEGIN SELECT RAISE(ABORT, 'a configuration version has a number from 1'); END
    """,
    """
    CREATE TRIGGER config_action_update BEFORE UPDATE ON config_action
    BEGIN SELECT RAISE(ABORT, 'a configuration action is never changed'); END
    """,
    """
    CREATE TRIGGER config_action_delete BEFORE DELETE ON config_action
    BEGIN SELECT RAISE(ABORT, 'a configuration action is never deleted'); END
    """,
    """
    CREATE TRIGGER config_action_insert BEFORE INSERT ON config_action
    WHEN EXISTS (SELECT 1 FROM config_action WHERE id = NEW.id)
    BEGIN SELECT RAISE(ABORT, 'a configuration action is never replaced'); END
    """,
    """
    CREATE TRIGGER config_action_rowid AFTER INSERT ON config_action
    WHEN NEW.id < 1
    BEGIN SELECT RAISE(ABORT, 'a configuration action has a number from 1'); END
    """,
    """
    CREATE TRIGGER correction_update BEFORE UPDATE ON correction
    WHEN NOT (
      OLD.reverted_at IS NULL AND NEW.reverted_at IS NOT NULL
      AND NEW.rowid IS OLD.rowid AND NEW.id IS OLD.id AND NEW.kind IS OLD.kind
      AND NEW.session_id IS OLD.session_id AND NEW.start_at IS OLD.start_at AND NEW.end_at IS OLD.end_at
      AND NEW.client_id IS OLD.client_id AND NEW.project_id IS OLD.project_id AND NEW.created_at IS OLD.created_at
    )
    BEGIN SELECT RAISE(ABORT, 'a correction is only reverted, and only once'); END
    """,
    """
    CREATE TRIGGER correction_delete BEFORE DELETE ON correction
    BEGIN SELECT RAISE(ABORT, 'a correction is never deleted'); END
    """,
    """
    CREATE TRIGGER correction_insert BEFORE INSERT ON correction
    WHEN EXISTS (SELECT 1 FROM correction WHERE id = NEW.id)
    BEGIN SELECT RAISE(ABORT, 'a correction is never replaced'); END
    """,
    """
    CREATE TRIGGER correction_insert_rowid BEFORE INSERT ON correction
    WHEN NEW.rowid <> -1 AND EXISTS (SELECT 1 FROM correction WHERE rowid = NEW.rowid)
    BEGIN SELECT RAISE(ABORT, 'a correction is never replaced'); END
    """,
    """
    CREATE TRIGGER correction_rowid AFTER INSERT ON correction
    WHEN NEW.rowid < 1
    BEGIN SELECT RAISE(ABORT, 'a correction has a rowid from 1'); END
    """,
    """
    CREATE TRIGGER report_snapshot_update BEFORE UPDATE ON report_snapshot
    BEGIN SELECT RAISE(ABORT, 'a saved report is never changed'); END
    """,
    """
    CREATE TRIGGER report_snapshot_delete BEFORE DELETE ON report_snapshot
    BEGIN SELECT RAISE(ABORT, 'a saved report is never deleted'); END
    """,
    """
    CREATE TRIGGER report_snapshot_insert BEFORE INSERT ON report_snapshot
    WHEN EXISTS (SELECT 1 FROM report_snapshot WHERE id = NEW.id)
    BEGIN SELECT RAISE(ABORT, 'a saved report is never replaced'); END
    """,
    """
    CREATE TRIGGER report_snapshot_insert_rowid BEFORE INSERT ON report_snapshot
    WHEN NEW.rowid <> -1 AND EXISTS (SELECT 1 FROM report_snapshot WHERE rowid = NEW.rowid)
    BEGIN SELECT RAISE(ABORT, 'a saved report is never replaced'); END
    """,
    """
    CREATE TRIGGER report_snapshot_rowid AFTER INSERT ON report_snapshot
    WHEN NEW.rowid < 1
    BEGIN SELECT RAISE(ABORT, 'a saved report has a rowid from 1'); END
    """,
    "CREATE INDEX observation_kind_at ON observation (kind, at)",
  ]

  @discardableResult
  static func make(at path: String, holding day: StoredDay, lines: [ReportLine]) throws -> PlainConnection {
    let source = try TemporaryDatabase()
    let database = try source.open()
    try day.store(in: database)
    try SnapshotStore(database: database).saveSnapshot(
      ReportSnapshot(
        id: "report-1", clientID: "client-a", startDay: "2026-01-01", endDay: "2026-01-31", lines: lines, createdAt: 1))
    try ConfigStore(database: database).setConfigFileHash("hash")

    let plain = try EarlierDatabase.make(at: path, observations: day.observations)
    for statement in addedSchema { try plain.execute(statement) }
    try plain.execute("INSERT INTO grdb_migrations VALUES ('first-usable-version')")
    try plain.execute("DELETE FROM tracker_run")
    try plain.execute("ATTACH '\(source.path)' AS source")
    for table in ["tracker_run"] + addedTables {
      try plain.execute("INSERT INTO main.\(table) SELECT * FROM source.\(table)")
    }
    try plain.execute("DETACH source")
    return plain
  }

  static func rows(_ plain: PlainConnection) throws -> [String: Set<[String?]>] {
    try Dictionary(uniqueKeysWithValues: tables.map { ($0, Set(try plain.dump($0))) })
  }
}
