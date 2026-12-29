import GRDB

enum Migrations {
  static var all: DatabaseMigrator {
    var migrator = DatabaseMigrator()
    migrator.registerMigration("recording") { try $0.execute(sql: recording) }
    return migrator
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
}
