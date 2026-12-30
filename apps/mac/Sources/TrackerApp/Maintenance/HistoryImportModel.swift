import Observation
import TrackerCollect

// Imported one by one: the type `Observation` of this module would hide the module of the same name from `@Observable`.
import struct TrackerCore.ImportRecord
import protocol TrackerCore.ImportStoring
import struct TrackerCore.TimeRange

@MainActor @Observable
final class HistoryImportModel {
  nonisolated static let oneSecond: @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(1)) }
  static let noImport = "No import yet"

  var days: ImportDays?

  private var records: Result<[ImportRecord], any Error>?

  private let followed: FollowedImport
  private let imports: any ImportStoring
  private let now: @Sendable () -> Int64
  private let time: LocalTime
  private let untilSeen: @Sendable () async throws -> Void
  private let reads = OneByOne()

  init(
    services: AppServices, now: @escaping @Sendable () -> Int64, time: LocalTime = LocalTime(), ends: ImportEnds,
    untilGivingUp: @escaping @Sendable () async throws -> Void = ImportStart.fiveSeconds,
    untilSeen: @escaping @Sendable () async throws -> Void = HistoryImportModel.oneSecond
  ) {
    self.untilSeen = untilSeen
    imports = services.imports
    self.now = now
    self.time = time
    followed = FollowedImport(importer: services.importer, time: time, ends: ends, untilGivingUp: untilGivingUp)
  }

  var running: RunningImport? {
    followed.isStarting ? .listing : followed.progress.flatMap { RunningImport($0, locale: time.locale) }
  }

  var canImport: Bool { followed.isKnown && running == nil }
  var wasFollowed: Bool { followed.wasFollowed }

  var last: LastImport? {
    guard case .success(let records) = records, let last = records.last else { return nil }
    return LastImport(last, latest: followed.progress, time: time)
  }

  var detail: String? {
    guard case .success = records else { return nil }
    return last?.days ?? Self.noImport
  }

  var problem: Explanation? {
    guard case .failure(let error) = records else { return nil }
    return .of(error, otherwise: "The last import could not be read.")
  }

  var failure: Explanation? {
    guard !followed.isStarting, let progress = followed.progress, case .failed(let failure, _) = progress.phase else {
      return nil
    }
    let result = ImportWords(progress, locale: time.locale).result
    return Explanation(text: [result.map { "\($0)." }, failure.reason].compactMap(\.self).joined(separator: " "))
  }

  func look() async {
    await reads.run { [self] in
      records = await Blocking.run { [imports] in Result { try imports.imports() } }
    }
  }

  func follow() async {
    await followed.follow { progress in
      if case .finished = progress?.phase { await self.look() }
    }
  }

  func askForDays() {
    if canImport { days = ImportDays(upTo: now(), in: time.timeZone) }
  }

  func cancelDays() { days = nil }

  func waitUntilTheCorrectionIsSeen() async {
    guard let days, days.hasUnseenCorrection, (try? await untilSeen()) != nil else { return }
    self.days?.correctionsWereSeen(upTo: days.corrections)
  }

  func confirmDays() async {
    guard let days, !days.hasUnseenCorrection else { return }
    self.days = nil
    guard canImport else { return }
    await followed.begin(days.range)
  }

  func tryAgain() async { await followed.tryAgain() }
}
