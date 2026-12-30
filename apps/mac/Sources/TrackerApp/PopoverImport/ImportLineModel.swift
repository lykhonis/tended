import Observation
import TrackerCollect

@MainActor @Observable
final class ImportLineModel {
  private var seenResult: ImportProgress?
  private var ranSinceOpening = false
  private let followed: FollowedImport
  private let time: LocalTime

  init(
    importer: any HistoryImporting, time: LocalTime = LocalTime(), ends: ImportEnds = ImportEnds(),
    untilGivingUp: @escaping @Sendable () async throws -> Void = ImportStart.fiveSeconds
  ) {
    self.time = time
    followed = FollowedImport(importer: importer, time: time, ends: ends, untilGivingUp: untilGivingUp)
  }

  var progress: ImportProgress? { followed.progress }
  var isSettled: Bool { followed.wasFollowed }
  var isStarting: Bool { followed.isStarting }

  var block: ImportLine? {
    guard let progress, progress != seenResult else { return nil }
    return ImportLine(progress, isLow: progress.hasEnded && !ranSinceOpening, time: time)
  }

  func popoverClosed() {
    resultWasShown()
    followed.closed()
    ranSinceOpening = false
  }

  func follow() async { await followed.follow(noteARun) }
  func tryAgain() async { await followed.tryAgain(noteARun) }

  func resultWasShown() {
    if case .finished = progress?.phase { seenResult = progress }
  }

  private func noteARun(_ progress: ImportProgress?) {
    if let progress, !progress.hasEnded { ranSinceOpening = true }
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
