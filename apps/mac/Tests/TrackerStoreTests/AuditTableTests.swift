import Testing
import TrackerCore
import TrackerStore

/// The rules of the tables that the migration `first-usable-version` adds, as plain SQL on a connection that sets no
/// pragma.
@Suite struct AuditTableTests {
  private static let auditTables = [
    "import_range", "import_session", "config_version", "config_action", "correction", "report_snapshot",
  ]

  /// Two rows for each table, the first with the `rowid` 1.
  private static let rows = [
    "INSERT INTO import_range VALUES ('imp-a', 10, 20, 30)",
    "INSERT INTO import_range VALUES ('imp-b', 20, 30, 40)",
    "INSERT INTO import_session VALUES ('imp-a', 'ses_first')",
    "INSERT INTO import_session VALUES ('imp-a', 'ses_second')",
    "INSERT INTO config_version VALUES (1, 'version: 1', '{}', 'app', 10, '2026-01-05')",
    "INSERT INTO config_version VALUES (2, 'version: 1 ', '{}', 'file', 20, '2026-01-06')",
    "INSERT INTO config_action VALUES (1, 1, 'apply_from', '2026-01-02', 11)",
    "INSERT INTO config_action VALUES (2, 1, 'undo', NULL, 12)",
    "INSERT INTO correction VALUES ('cor-a', 'assign', 'ses_first', 10, 20, 'client-a', 'website', 30, NULL)",
    "INSERT INTO correction VALUES ('cor-b', 'exclude', 'ses_first', NULL, NULL, NULL, NULL, 40, 50)",
    "INSERT INTO report_snapshot VALUES ('rep-a', 'client-a', '2026-01-01', '2026-01-31', '[]', 10)",
    "INSERT INTO report_snapshot VALUES ('rep-b', 'client-b', '2026-01-01', '2026-01-31', '[]', 20)",
  ]

  private let file: TemporaryDatabase
  private let plain: PlainConnection

  init() throws {
    file = try TemporaryDatabase()
    _ = try file.open()
    plain = try PlainConnection(path: file.path)
    for row in Self.rows { try plain.execute(row) }
  }

  private func stored(_ table: String) throws -> [[String?]] {
    try zip(plain.rows("SELECT rowid FROM \(table) ORDER BY rowid"), plain.dump(table)).map { $0 + $1 }
  }

  private func expectRefused(_ sql: String, on table: String) throws {
    let before = try stored(table)
    #expect(before.count == 2)
    #expect(throws: PlainSQLError.self, "\(sql)") { try plain.execute(sql) }
    #expect(try stored(table) == before)
  }

  // MARK: The migration

  /// What an earlier version of the app made is still made exactly so.
  @Test func theFirstMigrationIsAsItWas() throws {
    let made = try plain.rows("SELECT sql FROM sqlite_schema WHERE sql IS NOT NULL ORDER BY rowid").compactMap { $0[0] }
    #expect(Array(made.prefix(EarlierDatabase.schema.count)) == EarlierDatabase.schema)
  }

  @Test(arguments: auditTables + ["config_file"])
  func everyTableIsStrict(table: String) throws {
    #expect(try plain.rows("SELECT strict FROM pragma_table_list WHERE name = '\(table)'") == [["1"]])
  }

  @Test func theLatestObservationOfAKindIsFoundByAnIndex() throws {
    let plan = try plain.rows(
      "EXPLAIN QUERY PLAN SELECT id FROM observation WHERE kind = 'pause.started' AND at < 5 ORDER BY at DESC LIMIT 1")
    #expect(plan.count == 1)
    #expect(plan.first?.last??.contains("USING INDEX observation_kind_at (kind=? AND at<?)") == true)
  }

  // MARK: Changes

  @Test(arguments: auditTables)
  func aRowIsNeverDeleted(table: String) throws {
    try expectRefused("DELETE FROM \(table) WHERE rowid = 1", on: table)
    try expectRefused("DELETE FROM \(table)", on: table)
  }

  @Test(arguments: [
    ("import_range", "end_at = 99"), ("import_range", "id = 'imp-b'"),
    ("import_session", "session_id = 'ses_third'"), ("import_session", "session_id = 'ses_second'"),
    ("config_version", "document = '[]'"), ("config_version", "version = 2"),
    ("config_action", "day = '2026-01-03'"), ("config_action", "id = 2"),
    ("report_snapshot", "lines = '[1]'"), ("report_snapshot", "id = 'rep-b'"),
  ])
  func aRowIsNeverChanged(table: String, change: String) throws {
    for statement in ["UPDATE", "UPDATE OR REPLACE"] {
      try expectRefused("\(statement) \(table) SET \(change) WHERE rowid = 1", on: table)
    }
  }

  @Test(arguments: [
    "id = 'cor-c'", "id = 'cor-b'", "rowid = 2", "rowid = 9", "kind = 'exclude'", "session_id = 'ses_second'",
    "session_id = NULL", "start_at = 11", "end_at = 21", "client_id = 'client-b'", "project_id = NULL",
    "created_at = 31",
  ])
  func aCorrectionChangesOnlyByItsReversal(change: String) throws {
    for statement in ["UPDATE", "UPDATE OR REPLACE"] {
      try expectRefused("\(statement) correction SET \(change) WHERE id = 'cor-a'", on: "correction")
      try expectRefused("\(statement) correction SET \(change), reverted_at = 60 WHERE id = 'cor-a'", on: "correction")
    }
  }

  @Test func aCorrectionIsRevertedOnce() throws {
    #expect(try plain.execute("UPDATE correction SET reverted_at = 60 WHERE id = 'cor-a'") == 1)
    #expect(
      try plain.rows("SELECT * FROM correction WHERE id = 'cor-a'")
        == [["cor-a", "assign", "ses_first", "10", "20", "client-a", "website", "30", "60"]])
    for value in ["70", "60", "NULL"] {
      try expectRefused("UPDATE correction SET reverted_at = \(value) WHERE id = 'cor-a'", on: "correction")
    }
  }

  // MARK: Replacements

  /// For each table the key of the first row, with other values.
  private static let storedKeys = [
    ("import_range", "(id, start_at, end_at, created_at) VALUES ('imp-a', 1, 2, 3)"),
    ("import_session", "(import_id, session_id) VALUES ('imp-a', 'ses_first')"),
    ("config_version", "VALUES (1, 'other', '[]', 'file', 1, '2026-01-01')"),
    ("config_action", "VALUES (1, 1, 'undo', NULL, 1)"),
    ("correction", "VALUES ('cor-a', 'exclude', 'ses_other', NULL, NULL, NULL, NULL, 1, NULL)"),
    ("report_snapshot", "VALUES ('rep-a', 'client-b', '2026-01-01', '2026-01-02', '[1]', 1)"),
  ]

  @Test(arguments: storedKeys)
  func anInsertWithAStoredKeyFails(table: String, values: String) throws {
    for statement in ["INSERT", "INSERT OR REPLACE", "REPLACE"] {
      try expectRefused("\(statement) INTO \(table) \(values)", on: table)
    }
  }

  private func expectRefusedRowids(of table: String, _ columns: String, _ values: String) throws {
    for statement in ["INSERT", "INSERT OR REPLACE"] {
      for rowid in [1, 2, 0, -1, -2] {
        try expectRefused(
          "\(statement) INTO \(table) (rowid, \(columns)) VALUES (\(rowid), \(values))", on: table)
      }
    }
    #expect(try plain.execute("INSERT INTO \(table) (rowid, \(columns)) VALUES (3, \(values))") == 1)
  }

  @Test func aRowidNeverReplacesAnImport() throws {
    try expectRefusedRowids(of: "import_range", "id, start_at, end_at, created_at", "'imp-c', 1, 2, 3")
  }

  @Test func aRowidNeverReplacesASessionOfAnImport() throws {
    try expectRefusedRowids(of: "import_session", "import_id, session_id", "'imp-b', 'ses_first'")
  }

  @Test func aRowidNeverReplacesACorrection() throws {
    try expectRefusedRowids(of: "correction", "id, kind, session_id, created_at", "'cor-c', 'exclude', 'ses_other', 1")
  }

  @Test func aRowidNeverReplacesASnapshot() throws {
    try expectRefusedRowids(
      of: "report_snapshot", "id, client_id, start_day, end_day, lines, created_at",
      "'rep-c', 'client-a', '2026-01-01', '2026-01-02', '[]', 1")
  }

  /// SQLite gives -1 for a key it has still to choose, so a stored -1 would refuse every later row.
  @Test(arguments: [
    ("config_version", "'', '{}', 'app', 1, '2026-01-01'"), ("config_action", "1, 'undo', NULL, 1"),
  ])
  func aKeyBelowOneIsRefused(table: String, values: String) throws {
    for statement in ["INSERT", "INSERT OR REPLACE"] {
      for key in [0, -1, -2, Int64.min] {
        try expectRefused("\(statement) INTO \(table) VALUES (\(key), \(values))", on: table)
      }
    }
    #expect(try plain.execute("INSERT INTO \(table) VALUES (NULL, \(values))") == 1)
  }

  // MARK: Checks

  @Test(arguments: [
    "INSERT INTO config_version VALUES (3, '', '{}', 'other', 1, '2026-01-01')",
    "INSERT INTO config_action (version, kind, day, at) VALUES (1, 'other', NULL, 1)",
    "INSERT INTO config_action (version, kind, day, at) VALUES (1, 'apply_from', NULL, 1)",
    "INSERT INTO config_action (version, kind, day, at) VALUES (1, 'undo', '2026-01-01', 1)",
    "INSERT INTO correction VALUES ('cor-c', 'other', 'ses_first', NULL, NULL, 'client-a', NULL, 1, NULL)",
    "INSERT INTO correction VALUES ('cor-c', 'exclude', NULL, NULL, NULL, NULL, NULL, 1, NULL)",
    "INSERT INTO correction VALUES ('cor-c', 'exclude', 'ses_first', 1, NULL, NULL, NULL, 1, NULL)",
    "INSERT INTO correction VALUES ('cor-c', 'exclude', 'ses_first', NULL, 1, NULL, NULL, 1, NULL)",
    "INSERT INTO correction VALUES ('cor-c', 'assign', 'ses_first', NULL, NULL, NULL, NULL, 1, NULL)",
    "INSERT INTO config_file VALUES (2, 'hash')",
  ])
  func aRowThatSaysNothingClearIsRefused(sql: String) {
    #expect(throws: PlainSQLError.self) { try plain.execute(sql) }
  }

  @Test func theKeptHashIsReplaced() throws {
    try plain.execute("INSERT INTO config_file VALUES (1, 'first')")
    try plain.execute("INSERT OR REPLACE INTO config_file VALUES (1, 'second')")
    #expect(try plain.rows("SELECT * FROM config_file") == [["1", "second"]])
  }
}
