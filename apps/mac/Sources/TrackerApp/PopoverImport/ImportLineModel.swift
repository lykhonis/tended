import Observation
import TrackerCollect

@MainActor @Observable
final class ImportLineModel {
  private(set) var progress: ImportProgress?
  private(set) var isSettled = false

  private var seenResult: ImportProgress?
  private var ranSinceOpening = false
  @ObservationIgnored private var pendingStart: Int?
  @ObservationIgnored private var starts = 0
  @ObservationIgnored private var hasProgressSinceOpening = false
  private let importer: any HistoryImporting
  private let time: LocalTime
  private let untilGivingUp: @Sendable () async throws -> Void

  init(
    importer: any HistoryImporting, time: LocalTime = LocalTime(),
    untilGivingUp: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(5)) }
  ) {
    self.importer = importer
    self.time = time
    self.untilGivingUp = untilGivingUp
  }

  var block: ImportLine? {
    guard let progress, progress != seenResult else { return nil }
    return ImportLine(progress, isLow: progress.hasEnded && !ranSinceOpening, time: time)
  }

  func popoverClosed() {
    resultWasShown()
    (isSettled, hasProgressSinceOpening, ranSinceOpening) = (false, false, false)
  }

  func follow() async {
    for await progress in await importer.updates where !Task.isCancelled { take(progress) }
  }

  func resultWasShown() {
    if case .finished = progress?.phase { seenResult = progress }
  }

  func tryAgain() async {
    guard pendingStart == nil, let failed = progress, case .failed = failed.phase else { return }
    starts += 1
    let start = starts
    pendingStart = start
    switch await importer.retry(failed) {
    case .started: try? await untilGivingUp()
    case .refused: break
    case .outdated(let present): if pendingStart == start { take(present) }
    }
    if pendingStart == start { pendingStart = nil }
  }

  private func take(_ progress: ImportProgress?) {
    isSettled = hasProgressSinceOpening
    hasProgressSinceOpening = true
    if let progress, !progress.hasEnded { ranSinceOpening = true }
    guard progress != self.progress else { return }
    pendingStart = nil
    self.progress = progress
  }
}

extension ImportProgress {
  fileprivate var hasEnded: Bool {
    switch phase {
    case .listing, .reading: false
    case .finished, .failed: true
    }
  }
}
