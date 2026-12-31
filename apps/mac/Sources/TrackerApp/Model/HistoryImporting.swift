import TrackerCollect
import TrackerCore

public protocol HistoryImporting: Sendable {
  var progress: ImportProgress? { get async }
  var updates: AsyncStream<ImportProgress?> { get async }
  func start(range: TimeRange) async -> Bool
  func stop() async
}

extension HistoryImporter: HistoryImporting {}
