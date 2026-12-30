import Foundation
import GRDB

/// A later version of the app has migrated the file. It is left as it is.
public struct NewerDatabaseError: Error {
  public init() {}
}

/// The app's database file, with every table in place. The stores read and write through it.
public struct TrackerDatabase: Sendable {
  private static let lockTimeout: TimeInterval = 5

  let queue: DatabaseQueue

  /// Opens the file at `path`, or creates it. The folder must exist. A read or a write waits a few seconds for the
  /// lock of another process before it fails.
  ///
  /// Before a migration changes a file that holds data, the file is copied to `<path>.before-<migration>`. When that
  /// fails, this throws `MigrationCopyError`. A file of a later version of the app is neither migrated nor written to,
  /// and this throws `NewerDatabaseError`.
  public init(path: String) throws {
    var configuration = Configuration()
    configuration.busyMode = .timeout(Self.lockTimeout)
    queue = try DatabaseQueue(path: path, configuration: configuration)
    try Self.migrate(queue, copy: MigrationCopy(databasePath: path))
  }

  private static func migrate(_ queue: DatabaseQueue, copy: MigrationCopy) throws {
    // The first look keeps other openings from making the table before the second.
    let isNew = try queue.read { db in
      try !db.tableExists("grdb_migrations") || DatabaseMigrator().appliedIdentifiers(db).isEmpty
    }
    let migrator = Migrations.all { migration in if !isNew { try copy.make(before: migration) } }
    while true {
      guard try !queue.read(migrator.hasBeenSuperseded) else { throw NewerDatabaseError() }
      do {
        return try migrator.migrate(queue)
      } catch is MigratedMeanwhile {
        continue
      }
    }
  }
}
