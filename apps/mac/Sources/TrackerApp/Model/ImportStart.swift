import Observation
import TrackerCollect

// Imported alone: the type `Observation` of this module would hide the module of the same name from `@Observable`.
import struct TrackerCore.TimeRange

@MainActor @Observable
final class ImportStart {
  nonisolated static let fiveSeconds: @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(5)) }

  private var pending: Int?
  @ObservationIgnored private var count = 0
  private let importer: any HistoryImporting
  private let untilGivingUp: @Sendable () async throws -> Void

  init(importer: any HistoryImporting, untilGivingUp: @escaping @Sendable () async throws -> Void) {
    self.importer = importer
    self.untilGivingUp = untilGivingUp
  }

  var isPending: Bool { pending != nil }

  func begin(_ range: TimeRange, present: (ImportProgress?) -> Void) async {
    await run({ [importer] in await importer.start(range: range) ? .started : .refused }, present: present)
  }

  func retry(_ failed: ImportProgress, present: (ImportProgress?) -> Void) async {
    await run({ [importer] in await importer.retry(failed) }, present: present)
  }

  func clear() { pending = nil }

  private func run(_ start: () async -> ImportRetry, present: (ImportProgress?) -> Void) async {
    guard !isPending else { return }
    count += 1
    let own = count
    pending = own
    switch await start() {
    case .started: try? await untilGivingUp()
    case .refused:
      let progress = await importer.progress
      if pending == own { present(progress) }
    case .outdated(let progress): if pending == own { present(progress) }
    }
    if pending == own { clear() }
  }
}
