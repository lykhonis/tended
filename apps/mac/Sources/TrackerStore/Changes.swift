import Foundation
import GRDB
import OSLog

extension TrackerDatabase {
  private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "TrackerStore", category: "database")

  /// Tells of every transaction of this database value that changed a row, once it is committed. Writes of another
  /// process, or of another value for the same file, are not seen.
  var changes: AsyncStream<Void> {
    AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
      let observation = DatabaseRegionObservation(tracking: .fullDatabase).start(
        in: queue,
        onError: { error in
          // Without the texts, which can hold what was recorded.
          let error = error as NSError
          Self.log.error("Changes are not told any more: \(error.domain, privacy: .public) \(error.code)")
          continuation.finish()
        }, onChange: { _ in continuation.yield() })
      continuation.onTermination = { _ in observation.cancel() }
    }
  }
}
