import TrackerCollect
import TrackerCore

@testable import TrackerApp

struct RefusingImporter: HistoryImporting {
  let before: ImportProgress
  let after: ImportProgress
  private let isRefused = SharedValue(false)

  init(before: ImportProgress, after: ImportProgress) {
    self.before = before
    self.after = after
  }

  var progress: ImportProgress? { isRefused.value ? after : before }
  var updates: AsyncStream<ImportProgress?> { AsyncStream { $0.yield(before) } }

  func start(range: TimeRange) async -> Bool {
    isRefused.value = true
    return false
  }

  func stop() async {}
}
