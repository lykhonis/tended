import Foundation
import GRDB

/// The app's database file, with every table in place. The stores read and write through it.
public struct TrackerDatabase: Sendable {
  private static let lockTimeout: TimeInterval = 5

  let queue: DatabaseQueue

  /// Opens the file at `path`, or creates it. The folder must exist. A read or a write waits a few seconds for the
  /// lock of another process before it fails.
  public init(path: String) throws {
    var configuration = Configuration()
    configuration.busyMode = .timeout(Self.lockTimeout)
    queue = try DatabaseQueue(path: path, configuration: configuration)
    try Migrations.all.migrate(queue)
  }
}
