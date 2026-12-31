import Observation
import TrackerCollect

// Imported alone: the type `Observation` of this module would hide the module of the same name from `@Observable`.
import struct TrackerCore.TimeRange

@MainActor @Observable
final class FollowedImport {
  private(set) var progress: ImportProgress?
  private(set) var isKnown = false
  private(set) var wasFollowed = false

  @ObservationIgnored private var hasProgressSinceOpening = false
  private let importer: any HistoryImporting
  private let start: ImportStart
  private let ends: ImportEnds
  private let time: LocalTime

  init(
    importer: any HistoryImporting, time: LocalTime, ends: ImportEnds,
    untilGivingUp: @escaping @Sendable () async throws -> Void
  ) {
    self.importer = importer
    self.time = time
    self.ends = ends
    start = ImportStart(importer: importer, untilGivingUp: untilGivingUp)
  }

  var isStarting: Bool { start.isPending }

  func follow(_ took: @MainActor (ImportProgress?) async -> Void = { _ in }) async {
    (hasProgressSinceOpening, isKnown) = (false, false)
    for await progress in await importer.updates where !Task.isCancelled {
      take(progress)
      await took(progress)
    }
  }

  func closed() {
    start.clear()
    (wasFollowed, hasProgressSinceOpening) = (false, false)
  }

  func begin(_ range: TimeRange) async { await start.begin(range, present: take) }

  func tryAgain(_ took: (ImportProgress?) -> Void = { _ in }) async {
    guard let failed = progress, case .failed = failed.phase else { return }
    await start.retry(failed) {
      take($0)
      took($0)
    }
  }

  private func take(_ progress: ImportProgress?) {
    wasFollowed = hasProgressSinceOpening
    hasProgressSinceOpening = true
    isKnown = true
    guard progress != self.progress else { return }
    start.clear()
    self.progress = progress
    if wasFollowed { ends.tell(progress, locale: time.locale) }
  }
}
