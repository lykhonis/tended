import Foundation
import GRDB
import TrackerCore

public enum RunStoreError: Error, Equatable {
  case unknownRun(id: String)
}

public struct RunStore: RunRecording {
  private let queue: DatabaseQueue

  public init(database: TrackerDatabase) {
    queue = database.queue
  }

  public func startRun(at: Int64) throws -> String {
    let id = UUID().uuidString
    try queue.write {
      try $0.execute(
        sql: "INSERT INTO tracker_run (id, started_at, last_alive_at) VALUES (?, ?, ?)", arguments: [id, at, at])
    }
    return id
  }

  /// Leaves a stopped run as it is: a last sign of life can come after the stop.
  public func runAlive(id: String, at: Int64) throws {
    try update(id, set: "last_alive_at = IIF(stopped_at IS NULL, MAX(last_alive_at, ?), last_alive_at)", to: at)
  }

  public func stopRun(id: String, at: Int64) throws {
    try update(id, set: "stopped_at = MAX(last_alive_at, COALESCE(stopped_at, 0), ?)", to: at)
  }

  // The clock of the computer can go back; the times of a run cannot.
  private func update(_ id: String, set assignment: String, to at: Int64) throws {
    try queue.write { db in
      try db.execute(sql: "UPDATE tracker_run SET \(assignment) WHERE id = ?", arguments: [at, id])
      guard db.changesCount == 1 else { throw RunStoreError.unknownRun(id: id) }
    }
  }
}
