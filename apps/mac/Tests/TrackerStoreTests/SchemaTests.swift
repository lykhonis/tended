import Testing
import TrackerCore
import TrackerStore

@Suite struct SchemaTests {
  private let file: TemporaryDatabase
  private let store: ObservationStore
  private let plain: PlainConnection

  init() throws {
    file = try TemporaryDatabase()
    store = ObservationStore(database: try file.open())
    plain = try PlainConnection(path: file.path)
  }

  @Test(arguments: ["observation", "tracker_run", "spool_position", "ingest_issue"])
  func everyTableIsStrict(table: String) throws {
    #expect(try plain.rows("SELECT strict FROM pragma_table_list WHERE name = '\(table)'") == [["1"]])
  }

  @Test func openingTheFileAgainChangesNothing() throws {
    _ = try store.store(Samples.batch([Samples.run("a")], issues: [Samples.issue(offset: 10)]))
    let before = try file.bytes()
    let reopened = ObservationStore(database: try file.open())
    #expect(try reopened.observations(ObservationQuery()) == [Samples.run("a")])
    #expect(try file.bytes() == before)
  }

  @Test func openingFailsWhereNoFolderIs() {
    #expect(throws: (any Error).self) { try TrackerDatabase(path: file.path + ".missing/tracker.sqlite") }
  }

  @Test(arguments: [
    "UPDATE observation SET data = '{}'",
    "UPDATE OR REPLACE observation SET id = 'b' WHERE id = 'a'",
    "DELETE FROM observation",
    "UPDATE ingest_issue SET reason = 'damaged'",
    "DELETE FROM ingest_issue",
    """
    INSERT OR REPLACE INTO ingest_issue (id, file, offset, reason, at)
    SELECT id, 'other.jsonl', 99, 'damaged', 1 FROM ingest_issue WHERE offset = 10
    """,
    "INSERT OR REPLACE INTO ingest_issue (file, offset, reason, at) VALUES ('\(Samples.spoolFile)', 10, 'damaged', 1)",
  ])
  func aStoredRowCannotBeChanged(sql: String) throws {
    let batch = Samples.batch(
      [Samples.run("a"), Samples.run("b")], issues: [Samples.issue(offset: 10), Samples.issue(offset: 20)])
    _ = try store.store(batch)
    let observations = try plain.dump("observation")
    let issues = try plain.dump("ingest_issue")
    #expect(throws: PlainSQLError.self) { try plain.execute(sql) }
    #expect(try plain.dump("observation") == observations)
    #expect(try plain.dump("ingest_issue") == issues)
  }

  @Test(arguments: ["INSERT", "INSERT OR REPLACE", "INSERT OR IGNORE"])
  func anInsertWithAStoredIdentifierIsIgnored(statement: String) throws {
    _ = try store.insert([Samples.run("a")], receivedAt: Samples.receivedAt)
    let before = try plain.dump("observation")
    let changed = try plain.execute(
      """
      \(statement) INTO observation (id, source, kind, at, session_id, data, received_at)
      VALUES ('a', 'manual', 'pin.ended', 5, NULL, '{ }', 6)
      """)
    #expect(changed == 0)
    #expect(try plain.dump("observation") == before)
  }

  @Test(arguments: ["INSERT", "INSERT OR REPLACE", "INSERT OR IGNORE"])
  func anInsertThatNamesAStoredRowidFails(statement: String) throws {
    _ = try store.insert([Samples.run("a"), Samples.run("b")], receivedAt: Samples.receivedAt)
    let before = try dumpWithRowids()
    #expect(throws: PlainSQLError.self) { try insertPlain("new", rowid: 1, statement: statement) }
    #expect(try dumpWithRowids() == before)
  }

  @Test(arguments: [1, 2])
  func aStoredIdentifierWithAStoredRowidChangesNothing(rowid: Int) throws {
    _ = try store.insert([Samples.run("a"), Samples.run("b")], receivedAt: Samples.receivedAt)
    let before = try dumpWithRowids()
    // SQLite does not say which of the two insert triggers runs first: one ignores the row, the other fails.
    let changed = try? insertPlain("a", rowid: rowid, statement: "INSERT OR REPLACE")
    #expect((changed ?? 0) == 0)
    #expect(try dumpWithRowids() == before)
  }

  @Test(arguments: [-2, -1, 0], ["INSERT", "INSERT OR REPLACE"])
  func aRowidBelowOneIsRefused(rowid: Int, statement: String) throws {
    _ = try store.insert([Samples.run("a")], receivedAt: Samples.receivedAt)
    let before = try dumpWithRowids()
    #expect(throws: PlainSQLError.self) { try insertPlain("new", rowid: rowid, statement: statement) }
    #expect(try dumpWithRowids() == before)
    #expect(try insertPlain("new", rowid: nil, statement: statement) == 1)
  }

  @Test(arguments: [1, Int.max])
  func noStoredRowidStopsAnInsertWithoutOne(rowid: Int) throws {
    #expect(try insertPlain("planted", rowid: rowid, statement: "INSERT") == 1)
    for id in ["a", "b", "c"] {
      #expect(try insertPlain(id, rowid: nil, statement: "INSERT OR REPLACE") == 1)
    }
    #expect(try store.insert([Samples.run("d"), Samples.run("a")], receivedAt: Samples.receivedAt) == 1)
    #expect(try Set(plain.rows("SELECT id FROM observation")) == [["planted"], ["a"], ["b"], ["c"], ["d"]])
  }

  @Test func anIssueNeedsAKnownReason() {
    #expect(throws: PlainSQLError.self) {
      try plain.execute("INSERT INTO ingest_issue (file, offset, reason, at) VALUES ('a.jsonl', 1, 'other', 1)")
    }
  }

  private func insertPlain(_ id: String, rowid: Int?, statement: String) throws -> Int {
    try plain.execute(
      """
      \(statement) INTO observation (\(rowid == nil ? "" : "rowid, ")id, source, kind, at, session_id, data, received_at)
      VALUES (\(rowid.map { "\($0), " } ?? "")'\(id)', 'manual', 'pin.ended', 5, NULL, '{}', 6)
      """)
  }

  private func dumpWithRowids() throws -> [[String?]] {
    let rowids = try plain.rows("SELECT rowid FROM observation ORDER BY rowid")
    return try zip(rowids, plain.dump("observation")).map { $0 + $1 }
  }
}
