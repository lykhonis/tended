import Foundation
import Synchronization
import Testing
import TrackerCore
import TrackerStore

@Suite struct MigrationCopyTests {
  private static let newTables = Set(FirstUsableDatabase.addedTables)

  private static let databaseAndItsCopies = [
    "tracker.sqlite", "tracker.sqlite.before-first-usable-version", "tracker.sqlite.before-windows-and-chrome",
  ]

  private let file: TemporaryDatabase
  private var copy: String { file.path + ".before-first-usable-version" }
  private var secondCopy: String { file.path + ".before-windows-and-chrome" }
  private var partial: String { copy + ".partial" }
  private var folder: String { URL(filePath: file.path).deletingLastPathComponent().path(percentEncoded: false) }

  init() throws {
    file = try TemporaryDatabase()
  }

  private func names() throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
  }

  private func tables(_ plain: PlainConnection) throws -> Set<String> {
    Set(try plain.rows("SELECT name FROM sqlite_schema WHERE type = 'table'").compactMap { $0[0] })
  }

  /// The copy holds the rows, on its own, and none of the new tables.
  private func expectCopy(of rows: [String: Set<[String?]>]) throws {
    let alone = try TemporaryDatabase()
    try FileManager.default.copyItem(atPath: copy, toPath: alone.path)
    let plain = try PlainConnection(path: alone.path)
    #expect(try EarlierDatabase.rows(plain) == rows)
    #expect(try tables(plain).isDisjoint(with: Self.newTables))
    #expect(try plain.rows("SELECT identifier FROM grdb_migrations") == [["recording"]])
    #expect(try plain.rows("PRAGMA integrity_check") == [["ok"]])
  }

  private func expectMigrated(with rows: [String: Set<[String?]>]) throws {
    let plain = try PlainConnection(path: file.path)
    #expect(try tables(plain).isSuperset(of: Self.newTables))
    #expect(try EarlierDatabase.rows(plain) == rows)
    #expect(try plain.rows("PRAGMA integrity_check") == [["ok"]])
  }

  private func expectNothingMigrated(_ rows: [String: Set<[String?]>]) throws {
    let plain = try PlainConnection(path: file.path)
    #expect(try tables(plain).isDisjoint(with: Self.newTables))
    #expect(try EarlierDatabase.rows(plain) == rows)
  }

  // MARK: The copy

  @Test func theCopyHoldsEveryRowAndNoneOfTheNewTables() throws {
    let rows = try EarlierDatabase.rows(try EarlierDatabase.make(at: file.path))
    #expect(rows.values.allSatisfy { !$0.isEmpty })
    _ = try file.open()
    try expectCopy(of: rows)
    try expectMigrated(with: rows)
    #expect(try names() == Self.databaseAndItsCopies)
  }

  @Test func onlyTheOwnerCanReadTheCopy() throws {
    try EarlierDatabase.make(at: file.path)
    _ = try file.open()
    let attributes = try FileManager.default.attributesOfItem(atPath: copy)
    #expect(attributes[.posixPermissions] as? Int == 0o600)
  }

  /// The rows are only in the log, because the connection that wrote them is still open.
  @Test func theCopyHoldsTheRowsOfAnUnmergedLog() throws {
    let plain = try EarlierDatabase.make(at: file.path)
    _ = try plain.rows("PRAGMA journal_mode = WAL")
    _ = try plain.rows("PRAGMA wal_autocheckpoint = 0")
    let mainFile = try file.bytes()
    try plain.execute(
      "INSERT INTO observation VALUES ('late', 'manual', 'pin.ended', 5, NULL, '{}', 6)")
    #expect(try file.bytes() == mainFile)
    let rows = try EarlierDatabase.rows(plain)
    _ = try file.open()
    try expectCopy(of: rows)
    try expectMigrated(with: rows)
  }

  @Test func anOlderCopyIsReplaced() throws {
    let rows = try EarlierDatabase.rows(try EarlierDatabase.make(at: file.path))
    try Data("older".utf8).write(to: URL(filePath: copy))
    _ = try file.open()
    try expectCopy(of: rows)
  }

  @Test func aNewDatabaseIsNotCopied() throws {
    _ = try file.open()
    #expect(try names() == ["tracker.sqlite"])
  }

  @Test func aMigratedDatabaseIsNotCopiedAgain() throws {
    try EarlierDatabase.make(at: file.path)
    _ = try file.open()
    for copy in [copy, secondCopy] { try FileManager.default.removeItem(atPath: copy) }
    _ = try file.open()
    #expect(try names() == ["tracker.sqlite"])
  }

  // MARK: Stops

  /// What a stop leaves at each step: while the copy is written, before its rename, and before the migration.
  @Test(arguments: ["half a copy", "a whole copy without its name", "a copy and no migration", "all of them"])
  func theNextOpeningAfterAStopCopiesAndMigrates(stop: String) throws {
    let plain = try EarlierDatabase.make(at: file.path)
    let whole = try file.bytes()
    try plain.execute("INSERT INTO observation VALUES ('late', 'manual', 'pin.ended', 5, NULL, '{}', 6)")
    let rows = try EarlierDatabase.rows(plain)
    if stop == "half a copy" { try whole.prefix(whole.count / 2).write(to: URL(filePath: partial)) }
    if stop == "a whole copy without its name" { try whole.write(to: URL(filePath: partial)) }
    if stop == "a copy and no migration" { try whole.write(to: URL(filePath: copy)) }
    if stop == "all of them" {
      try whole.write(to: URL(filePath: partial))
      try whole.write(to: URL(filePath: copy))
    }
    _ = try file.open()
    try expectCopy(of: rows)
    try expectMigrated(with: rows)
    #expect(try names() == Self.databaseAndItsCopies)
  }

  @Test func aMigrationThatFailsLeavesTheDatabaseAsItWasBesideItsCopy() throws {
    let plain = try EarlierDatabase.make(at: file.path)
    let rows = try EarlierDatabase.rows(plain)
    // The migration makes this one last.
    try plain.execute("CREATE INDEX observation_kind_at ON observation (id)")
    #expect(throws: (any Error).self) { try file.open() }
    try expectNothingMigrated(rows)
    try expectCopy(of: rows)
    try plain.execute("DROP INDEX observation_kind_at")
    _ = try file.open()
    try expectMigrated(with: rows)
    try expectCopy(of: rows)
  }

  // MARK: A copy that fails

  /// A folder in the place of a file cannot be replaced by one.
  @Test(arguments: [".partial", ""])
  func withoutACopyNothingIsMigrated(suffix: String) throws {
    let rows = try EarlierDatabase.rows(try EarlierDatabase.make(at: file.path))
    let before = try file.bytes()
    let obstacle = copy + suffix
    try FileManager.default.createDirectory(atPath: obstacle + "/inside", withIntermediateDirectories: true)

    let error = #expect(throws: MigrationCopyError.self) { try file.open() }
    #expect(error?.path == copy)
    #expect(try file.bytes() == before)
    try expectNothingMigrated(rows)
    #expect(FileManager.default.fileExists(atPath: obstacle + "/inside"))
    #expect(try names() == ["tracker.sqlite", URL(filePath: obstacle).lastPathComponent])

    try FileManager.default.removeItem(atPath: obstacle)
    _ = try file.open()
    try expectCopy(of: rows)
    try expectMigrated(with: rows)
  }

  @Test func whenTheSecondCopyFailsOnlyTheFirstMigrationHasRun() throws {
    let rows = try EarlierDatabase.rows(try EarlierDatabase.make(at: file.path))
    try FileManager.default.createDirectory(atPath: secondCopy + "/inside", withIntermediateDirectories: true)

    let error = #expect(throws: MigrationCopyError.self) { try file.open() }
    #expect(error?.path == secondCopy)
    let plain = try PlainConnection(path: file.path)
    #expect(
      try plain.rows("SELECT identifier FROM grdb_migrations ORDER BY rowid")
        == [["recording"], ["first-usable-version"]])
    #expect(try !tables(plain).contains("capture_review"))
    try expectCopy(of: rows)
    try expectMigrated(with: rows)

    try FileManager.default.removeItem(atPath: secondCopy)
    _ = try file.open()
    #expect(try tables(plain).contains("capture_review"))
    try expectMigrated(with: rows)
  }

  @Test func aFolderThatCannotBeWrittenStopsTheMigration() throws {
    let rows = try EarlierDatabase.rows(try EarlierDatabase.make(at: file.path))
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
    #expect(throws: MigrationCopyError.self) { try file.open() }
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
    try expectNothingMigrated(rows)
    _ = try file.open()
    try expectCopy(of: rows)
  }

  // MARK: Two openings

  @Test(arguments: 0..<10)
  func openingsThatMeetMigrateOnceAndKeepTheCopy(round: Int) async throws {
    let rows = try EarlierDatabase.rows(try EarlierDatabase.make(at: file.path))
    try await withThrowingTaskGroup { group in
      for _ in 0..<4 { group.addTask { [path = file.path] in _ = try TrackerDatabase(path: path) } }
      try await group.waitForAll()
    }
    try expectCopy(of: rows)
    try expectMigrated(with: rows)
    #expect(try names() == Self.databaseAndItsCopies)
  }

  @Test(arguments: 0..<30)
  func openingsOfANewFileThatMeetMakeItOnce(round: Int) async throws {
    try await withThrowingTaskGroup { group in
      for _ in 0..<4 { group.addTask { [path = file.path] in _ = try TrackerDatabase(path: path) } }
      try await group.waitForAll()
    }
    let applied = try PlainConnection(path: file.path).rows("SELECT identifier FROM grdb_migrations ORDER BY rowid")
    #expect(applied == [["recording"], ["first-usable-version"], ["windows-and-chrome"]])
    // One that comes between two migrations copies a file without rows.
    for copy in [copy, secondCopy] where FileManager.default.fileExists(atPath: copy) {
      #expect(try PlainConnection(path: copy).dump("observation").isEmpty)
    }
  }

  /// The other one has the lock when this one looks, and has migrated when this one gets it.
  @Test func anOpeningThatComesSecondMakesNoCopyOfTheMigratedDatabase() throws {
    let plain = try EarlierDatabase.make(at: file.path)
    let rows = try EarlierDatabase.rows(plain)
    let migrated = try TemporaryDatabase()
    _ = try migrated.open()
    let added = try PlainConnection(path: migrated.path).rows("SELECT sql FROM sqlite_schema WHERE sql IS NOT NULL")
      .compactMap { $0[0] }.filter { !EarlierDatabase.schema.contains($0) }

    try plain.execute("BEGIN IMMEDIATE")
    let opened = Mutex<Result<Void, any Error>?>(nil)
    let opening = DispatchGroup()
    DispatchQueue.global().async(group: opening) { [path = file.path] in
      let result = Result { _ = try TrackerDatabase(path: path) }
      opened.withLock { $0 = result }
    }
    Thread.sleep(forTimeInterval: 0.2)
    for statement in added { try plain.execute(statement) }
    try plain.execute("INSERT INTO grdb_migrations VALUES ('first-usable-version'), ('windows-and-chrome')")
    try plain.execute("COMMIT")
    opening.wait()
    try opened.withLock { $0 }?.get()
    #expect(try names() == ["tracker.sqlite"])
    try expectMigrated(with: rows)
  }
}
