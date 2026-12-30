import Foundation
import Testing
import TrackerCore
import TrackerStore

/// A file that a later version of the app has migrated.
@Suite struct NewerDatabaseTests {
  private let file: TemporaryDatabase

  init() throws {
    file = try TemporaryDatabase()
  }

  @Test func itIsRefusedAndNotTouched() throws {
    _ = try ObservationStore(database: try file.open()).insert([Samples.run("a")], receivedAt: 1)
    try migrateLater(try PlainConnection(path: file.path))
    try expectRefusedUntouched()
  }

  /// The later version may have dropped a migration that this one would still run.
  @Test func itIsRefusedAlsoWithAMigrationOfOursMissing() throws {
    try migrateLater(try EarlierDatabase.make(at: file.path))
    try expectRefusedUntouched()
  }

  private func migrateLater(_ plain: PlainConnection) throws {
    try plain.execute("INSERT INTO grdb_migrations VALUES ('from-a-later-version')")
    try plain.execute("CREATE TABLE later (id TEXT PRIMARY KEY)")
  }

  private func expectRefusedUntouched() throws {
    let before = try file.bytes()
    let folder = (file.path as NSString).deletingLastPathComponent
    let names = try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
    #expect(throws: NewerDatabaseError.self) { try file.open() }
    #expect(try file.bytes() == before)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder).sorted() == names)
  }
}
