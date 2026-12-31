import Foundation
import Testing
import TrackerCore
import TrackerStore
import TrackerTestSupport

@Suite struct WindowMigrationTests {
  private static let days = [
    "app-not-running", "currency-change", "shared-folder", "shared-repository-pinned", "shared-repository-time-range",
  ]

  private struct Versions: Decodable {
    let versions: [ConfigVersion]
  }

  private let file: TemporaryDatabase
  private var copy: String { file.path + ".before-windows-and-chrome" }
  private var folder: String { URL(filePath: file.path).deletingLastPathComponent().path(percentEncoded: false) }

  init() throws {
    file = try TemporaryDatabase()
  }

  private func fixture(_ name: String) throws -> CalculationInput {
    try JSONDecoder().decode(CalculationInput.self, from: Data(contentsOf: Fixtures.url("days/\(name).json")))
  }

  private func makeDatabase(holding input: CalculationInput) throws -> PlainConnection {
    let versions = try JSONDecoder().decode(Versions.self, from: JSONEncoder().encode(input.config)).versions
    let day = StoredDay(
      observations: input.observations, appRuns: input.appRuns, imports: input.imports,
      corrections: input.corrections, versions: versions, now: input.now)
    return try FirstUsableDatabase.make(at: file.path, holding: day, lines: Calculation.run(input).lines)
  }

  private func schema(_ plain: PlainConnection) throws -> Set<String> {
    let rows = try plain.rows(
      "SELECT sql FROM sqlite_schema WHERE sql IS NOT NULL AND tbl_name <> 'capture_review'")
    return Set(rows.compactMap { $0[0] })
  }

  private func migrations(_ plain: PlainConnection) throws -> [[String?]] {
    try plain.rows("SELECT identifier FROM grdb_migrations ORDER BY rowid")
  }

  @Test(arguments: days)
  func onlyTheTableOfReviewsIsNew(day: String) throws {
    let input = try fixture(day)
    let plain = try makeDatabase(holding: input)
    let rows = try FirstUsableDatabase.rows(plain)
    let database = try file.open()

    #expect(try FirstUsableDatabase.rows(plain) == rows)
    #expect(try schema(plain) == Set(FirstUsableDatabase.schema))
    #expect(try migrations(plain) == [["recording"], ["first-usable-version"], ["windows-and-chrome"]])
    #expect(try plain.rows("SELECT strict FROM pragma_table_list WHERE name = 'capture_review'") == [["1"]])
    #expect(try plain.dump("capture_review").isEmpty)
    #expect(try plain.rows("PRAGMA integrity_check") == [["ok"]])
    let loaded = try CalculationLoader(database: database).calculationInput(
      range: input.range, now: input.now, config: nil)
    #expect(Calculation.run(loaded) == Calculation.run(input))
  }

  @Test(arguments: days)
  func theCopyIsTheDatabaseBeforeTheMigration(day: String) throws {
    let rows = try FirstUsableDatabase.rows(try makeDatabase(holding: try fixture(day)))
    _ = try file.open()
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
        == ["tracker.sqlite", "tracker.sqlite.before-windows-and-chrome"])
    let plain = try PlainConnection(path: copy)
    #expect(try FirstUsableDatabase.rows(plain) == rows)
    #expect(try schema(plain) == Set(FirstUsableDatabase.schema))
    #expect(try migrations(plain) == [["recording"], ["first-usable-version"]])
    #expect(try plain.rows("SELECT name FROM sqlite_schema WHERE tbl_name = 'capture_review'").isEmpty)
    #expect(try plain.rows("PRAGMA integrity_check") == [["ok"]])
  }

  /// A folder in the place of a file cannot be replaced by one.
  @Test(arguments: [".partial", ""])
  func withoutACopyNothingIsMigrated(suffix: String) throws {
    let plain = try makeDatabase(holding: try fixture("shared-repository-time-range"))
    let before = try file.bytes()
    try FileManager.default.createDirectory(atPath: copy + suffix + "/inside", withIntermediateDirectories: true)

    let error = #expect(throws: MigrationCopyError.self) { try file.open() }
    #expect(error?.path == copy)
    #expect(try file.bytes() == before)
    #expect(try migrations(plain) == [["recording"], ["first-usable-version"]])

    try FileManager.default.removeItem(atPath: copy + suffix)
    _ = try file.open()
    #expect(try migrations(plain).last == ["windows-and-chrome"])
  }
}
