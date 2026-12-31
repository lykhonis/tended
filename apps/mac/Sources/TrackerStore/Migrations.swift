import GRDB

/// Another opening of the file ran the migration while this one waited for its turn.
struct MigratedMeanwhile: Error {}

enum Migrations {
  /// `prepare` gets the name of a migration when its transaction has the write lock and has changed nothing yet. The
  /// first one has nothing to prepare for.
  static func all(prepare: @escaping @Sendable (String) throws -> Void) -> DatabaseMigrator {
    var migrator = DatabaseMigrator()
    register("recording", recording, in: &migrator) { _ in }
    register("first-usable-version", firstUsableVersion, in: &migrator, prepare: prepare)
    register("windows-and-chrome", windowsAndChrome, in: &migrator, prepare: prepare)
    return migrator
  }

  private static func register(
    _ name: String, _ sql: String, in migrator: inout DatabaseMigrator,
    prepare: @escaping @Sendable (String) throws -> Void
  ) {
    migrator.registerMigration(name) { db in
      // The list of what is still to run was read before the lock was held.
      guard try !DatabaseMigrator().appliedIdentifiers(db).contains(name) else { throw MigratedMeanwhile() }
      try prepare(name)
      try db.execute(sql: sql)
    }
  }

  // INSERT OR REPLACE removes a stored row without firing its delete trigger, so the insert triggers refuse it first.
  // Before an insert, NEW.rowid is -1 when the statement names no rowid, so -1 never counts as naming a stored row.
  // After the insert it is the real rowid, and a row below 1 is refused, so no row is ever stored at -1.
  private static let recording = """
    CREATE TABLE observation (
      id          TEXT PRIMARY KEY,
      source      TEXT NOT NULL,
      kind        TEXT NOT NULL,
      at          INTEGER NOT NULL,
      session_id  TEXT,
      data        TEXT NOT NULL,
      received_at INTEGER NOT NULL
    ) STRICT;
    CREATE INDEX observation_at ON observation (at);
    CREATE INDEX observation_session ON observation (session_id, at);

    CREATE TABLE tracker_run (
      id            TEXT PRIMARY KEY,
      started_at    INTEGER NOT NULL,
      last_alive_at INTEGER NOT NULL,
      stopped_at    INTEGER
    ) STRICT;

    CREATE TABLE spool_position (
      file   TEXT PRIMARY KEY,
      offset INTEGER NOT NULL
    ) STRICT;

    CREATE TABLE ingest_issue (
      id     INTEGER PRIMARY KEY,
      file   TEXT NOT NULL,
      offset INTEGER NOT NULL,
      reason TEXT NOT NULL CHECK (
        reason IN ('damaged', 'notJSON', 'unsupportedVersion', 'unknownKind', 'wrongShape', 'oversized')
      ),
      at     INTEGER NOT NULL,
      UNIQUE (file, offset)
    ) STRICT;

    CREATE TRIGGER observation_update BEFORE UPDATE ON observation
    BEGIN SELECT RAISE(ABORT, 'an observation is never changed'); END;
    CREATE TRIGGER observation_delete BEFORE DELETE ON observation
    BEGIN SELECT RAISE(ABORT, 'an observation is never deleted'); END;
    CREATE TRIGGER observation_insert BEFORE INSERT ON observation
    WHEN EXISTS (SELECT 1 FROM observation WHERE id = NEW.id)
    BEGIN SELECT RAISE(IGNORE); END;
    CREATE TRIGGER observation_insert_rowid BEFORE INSERT ON observation
    WHEN NEW.rowid <> -1 AND EXISTS (SELECT 1 FROM observation WHERE rowid = NEW.rowid)
    BEGIN SELECT RAISE(ABORT, 'an observation is never replaced'); END;
    CREATE TRIGGER observation_rowid AFTER INSERT ON observation
    WHEN NEW.rowid < 1
    BEGIN SELECT RAISE(ABORT, 'an observation has a rowid from 1'); END;

    CREATE TRIGGER ingest_issue_update BEFORE UPDATE ON ingest_issue
    BEGIN SELECT RAISE(ABORT, 'an ingest issue is never changed'); END;
    CREATE TRIGGER ingest_issue_delete BEFORE DELETE ON ingest_issue
    BEGIN SELECT RAISE(ABORT, 'an ingest issue is never deleted'); END;
    CREATE TRIGGER ingest_issue_insert BEFORE INSERT ON ingest_issue
    WHEN EXISTS (SELECT 1 FROM ingest_issue WHERE id = NEW.id OR (file = NEW.file AND offset = NEW.offset))
    BEGIN SELECT RAISE(ABORT, 'an ingest issue is never replaced'); END;
    """

  // The triggers are those of the first migration. A table whose key is its rowid needs none against the
  // rowid of a stored row.
  private static let firstUsableVersion = """
    CREATE TABLE import_range (
      id         TEXT PRIMARY KEY,
      start_at   INTEGER NOT NULL,
      end_at     INTEGER NOT NULL,
      created_at INTEGER NOT NULL
    ) STRICT;

    CREATE TABLE import_session (
      import_id  TEXT NOT NULL REFERENCES import_range (id),
      session_id TEXT NOT NULL,
      PRIMARY KEY (import_id, session_id)
    ) STRICT;

    CREATE TABLE config_version (
      version      INTEGER PRIMARY KEY,
      source       TEXT NOT NULL,
      document     TEXT NOT NULL,
      origin       TEXT NOT NULL CHECK (origin IN ('app', 'file')),
      accepted_at  INTEGER NOT NULL,
      accepted_day TEXT NOT NULL
    ) STRICT;

    CREATE TABLE config_action (
      id      INTEGER PRIMARY KEY,
      version INTEGER NOT NULL REFERENCES config_version (version),
      kind    TEXT NOT NULL CHECK (kind IN ('apply_from', 'undo')),
      day     TEXT,
      at      INTEGER NOT NULL,
      CHECK ((kind = 'apply_from') = (day IS NOT NULL))
    ) STRICT;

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
    ) STRICT;

    CREATE TABLE report_snapshot (
      id         TEXT PRIMARY KEY,
      client_id  TEXT NOT NULL,
      start_day  TEXT NOT NULL,
      end_day    TEXT NOT NULL,
      lines      TEXT NOT NULL,
      created_at INTEGER NOT NULL
    ) STRICT;

    CREATE TABLE config_file (
      id     INTEGER PRIMARY KEY CHECK (id = 1),
      sha256 TEXT NOT NULL
    ) STRICT;

    CREATE TRIGGER import_range_update BEFORE UPDATE ON import_range
    BEGIN SELECT RAISE(ABORT, 'an import is never changed'); END;
    CREATE TRIGGER import_range_delete BEFORE DELETE ON import_range
    BEGIN SELECT RAISE(ABORT, 'an import is never deleted'); END;
    CREATE TRIGGER import_range_insert BEFORE INSERT ON import_range
    WHEN EXISTS (SELECT 1 FROM import_range WHERE id = NEW.id)
    BEGIN SELECT RAISE(ABORT, 'an import is never replaced'); END;
    CREATE TRIGGER import_range_insert_rowid BEFORE INSERT ON import_range
    WHEN NEW.rowid <> -1 AND EXISTS (SELECT 1 FROM import_range WHERE rowid = NEW.rowid)
    BEGIN SELECT RAISE(ABORT, 'an import is never replaced'); END;
    CREATE TRIGGER import_range_rowid AFTER INSERT ON import_range
    WHEN NEW.rowid < 1
    BEGIN SELECT RAISE(ABORT, 'an import has a rowid from 1'); END;

    CREATE TRIGGER import_session_update BEFORE UPDATE ON import_session
    BEGIN SELECT RAISE(ABORT, 'a session of an import is never changed'); END;
    CREATE TRIGGER import_session_delete BEFORE DELETE ON import_session
    BEGIN SELECT RAISE(ABORT, 'a session of an import is never deleted'); END;
    CREATE TRIGGER import_session_insert BEFORE INSERT ON import_session
    WHEN EXISTS (SELECT 1 FROM import_session WHERE import_id = NEW.import_id AND session_id = NEW.session_id)
    BEGIN SELECT RAISE(ABORT, 'a session of an import is never replaced'); END;
    CREATE TRIGGER import_session_insert_rowid BEFORE INSERT ON import_session
    WHEN NEW.rowid <> -1 AND EXISTS (SELECT 1 FROM import_session WHERE rowid = NEW.rowid)
    BEGIN SELECT RAISE(ABORT, 'a session of an import is never replaced'); END;
    CREATE TRIGGER import_session_rowid AFTER INSERT ON import_session
    WHEN NEW.rowid < 1
    BEGIN SELECT RAISE(ABORT, 'a session of an import has a rowid from 1'); END;

    CREATE TRIGGER config_version_update BEFORE UPDATE ON config_version
    BEGIN SELECT RAISE(ABORT, 'a configuration version is never changed'); END;
    CREATE TRIGGER config_version_delete BEFORE DELETE ON config_version
    BEGIN SELECT RAISE(ABORT, 'a configuration version is never deleted'); END;
    CREATE TRIGGER config_version_insert BEFORE INSERT ON config_version
    WHEN EXISTS (SELECT 1 FROM config_version WHERE version = NEW.version)
    BEGIN SELECT RAISE(ABORT, 'a configuration version is never replaced'); END;
    CREATE TRIGGER config_version_rowid AFTER INSERT ON config_version
    WHEN NEW.version < 1
    BEGIN SELECT RAISE(ABORT, 'a configuration version has a number from 1'); END;

    CREATE TRIGGER config_action_update BEFORE UPDATE ON config_action
    BEGIN SELECT RAISE(ABORT, 'a configuration action is never changed'); END;
    CREATE TRIGGER config_action_delete BEFORE DELETE ON config_action
    BEGIN SELECT RAISE(ABORT, 'a configuration action is never deleted'); END;
    CREATE TRIGGER config_action_insert BEFORE INSERT ON config_action
    WHEN EXISTS (SELECT 1 FROM config_action WHERE id = NEW.id)
    BEGIN SELECT RAISE(ABORT, 'a configuration action is never replaced'); END;
    CREATE TRIGGER config_action_rowid AFTER INSERT ON config_action
    WHEN NEW.id < 1
    BEGIN SELECT RAISE(ABORT, 'a configuration action has a number from 1'); END;

    CREATE TRIGGER correction_update BEFORE UPDATE ON correction
    WHEN NOT (
      OLD.reverted_at IS NULL AND NEW.reverted_at IS NOT NULL
      AND NEW.rowid IS OLD.rowid AND NEW.id IS OLD.id AND NEW.kind IS OLD.kind
      AND NEW.session_id IS OLD.session_id AND NEW.start_at IS OLD.start_at AND NEW.end_at IS OLD.end_at
      AND NEW.client_id IS OLD.client_id AND NEW.project_id IS OLD.project_id AND NEW.created_at IS OLD.created_at
    )
    BEGIN SELECT RAISE(ABORT, 'a correction is only reverted, and only once'); END;
    CREATE TRIGGER correction_delete BEFORE DELETE ON correction
    BEGIN SELECT RAISE(ABORT, 'a correction is never deleted'); END;
    CREATE TRIGGER correction_insert BEFORE INSERT ON correction
    WHEN EXISTS (SELECT 1 FROM correction WHERE id = NEW.id)
    BEGIN SELECT RAISE(ABORT, 'a correction is never replaced'); END;
    CREATE TRIGGER correction_insert_rowid BEFORE INSERT ON correction
    WHEN NEW.rowid <> -1 AND EXISTS (SELECT 1 FROM correction WHERE rowid = NEW.rowid)
    BEGIN SELECT RAISE(ABORT, 'a correction is never replaced'); END;
    CREATE TRIGGER correction_rowid AFTER INSERT ON correction
    WHEN NEW.rowid < 1
    BEGIN SELECT RAISE(ABORT, 'a correction has a rowid from 1'); END;

    CREATE TRIGGER report_snapshot_update BEFORE UPDATE ON report_snapshot
    BEGIN SELECT RAISE(ABORT, 'a saved report is never changed'); END;
    CREATE TRIGGER report_snapshot_delete BEFORE DELETE ON report_snapshot
    BEGIN SELECT RAISE(ABORT, 'a saved report is never deleted'); END;
    CREATE TRIGGER report_snapshot_insert BEFORE INSERT ON report_snapshot
    WHEN EXISTS (SELECT 1 FROM report_snapshot WHERE id = NEW.id)
    BEGIN SELECT RAISE(ABORT, 'a saved report is never replaced'); END;
    CREATE TRIGGER report_snapshot_insert_rowid BEFORE INSERT ON report_snapshot
    WHEN NEW.rowid <> -1 AND EXISTS (SELECT 1 FROM report_snapshot WHERE rowid = NEW.rowid)
    BEGIN SELECT RAISE(ABORT, 'a saved report is never replaced'); END;
    CREATE TRIGGER report_snapshot_rowid AFTER INSERT ON report_snapshot
    WHEN NEW.rowid < 1
    BEGIN SELECT RAISE(ABORT, 'a saved report has a rowid from 1'); END;

    CREATE INDEX observation_kind_at ON observation (kind, at);
    """

  private static let windowsAndChrome = """
    CREATE TABLE capture_review (
      version INTEGER PRIMARY KEY REFERENCES config_version (version),
      at      INTEGER NOT NULL
    ) STRICT;
    CREATE TRIGGER capture_review_update BEFORE UPDATE ON capture_review
    BEGIN SELECT RAISE(ABORT, 'a review of capture changes is never changed'); END;
    CREATE TRIGGER capture_review_delete BEFORE DELETE ON capture_review
    BEGIN SELECT RAISE(ABORT, 'a review of capture changes is never deleted'); END;
    CREATE TRIGGER capture_review_insert BEFORE INSERT ON capture_review
    WHEN EXISTS (SELECT 1 FROM capture_review WHERE version = NEW.version)
    BEGIN SELECT RAISE(IGNORE); END;
    """
}
