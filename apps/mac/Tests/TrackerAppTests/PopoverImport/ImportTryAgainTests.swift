import Foundation
import Testing
import TrackerCollect
import TrackerCore
import TrackerStore

@testable import TrackerApp

@MainActor @Suite(.timeLimit(.minutes(1))) struct ImportTryAgainTests {
  private nonisolated static let earlier = TimeRange(start: 0, end: 86_400_000)
  private nonisolated static let later = TimeRange(start: 86_400_000, end: 172_800_000)

  private static func ended(_ range: TimeRange, _ phase: ImportPhase) -> ImportProgress {
    ImportProgress(
      range: range, phase: phase, sessionsDone: 1, sessionsTotal: 1, sessionsSkipped: 0, recent: [], secondsLeft: nil)
  }

  private static func finished(_ range: TimeRange) -> ImportPhase {
    .finished(ImportSummary(range: range, sessionsStored: 1, observationsStored: 1, skipped: [:]), at: 2)
  }

  private func failWhileOpen(_ importer: FakeHistoryImporter, _ model: ImportLineModel) async {
    importer.progress = Self.ended(Self.earlier, .failed(.storeFailed, at: 1))
    let following = Task { await model.follow() }
    await until { model.block?.action == .tryAgain }
    model.popoverClosed()
    following.cancel()
    await following.value
  }

  @Test(arguments: [earlier, later])
  func afterANewerImportFinishedAPressStartsNothing(range: TimeRange) async {
    let importer = FakeHistoryImporter()
    let model = ImportLineModel(importer: importer, untilGivingUp: {})
    await failWhileOpen(importer, model)
    importer.progress = Self.ended(range, Self.finished(range))
    await model.tryAgain()
    #expect(importer.calls.isEmpty)
    #expect(model.progress == importer.progress && model.block?.action == .show)
  }

  @Test func afterANewerImportFailedTheNextPressStartsItsRange() async {
    let importer = FakeHistoryImporter()
    let model = ImportLineModel(importer: importer, untilGivingUp: {})
    await failWhileOpen(importer, model)
    importer.progress = Self.ended(Self.later, .failed(.opencodeFailed, at: 2))
    await model.tryAgain()
    #expect(importer.calls.isEmpty && model.progress == importer.progress)
    await model.tryAgain()
    #expect(importer.calls == [.start(Self.later)])
  }

  @Test func twoPressesAfterAFailureHalfwayStoreWhatAFreshImportStores() async throws {
    let sessions = 5
    try await withTemporaryFolder { folder in
      let fresh = try Stores(path: "\(folder)/fresh.sqlite")
      _ = try await fresh.importer(SampleOpencode(sessions: sessions)).run(range: Self.earlier)

      let stores = try Stores(path: "\(folder)/again.sqlite", failingInsert: 3)
      let opencode = SampleOpencode(sessions: sessions)
      let importer = stores.importer(opencode)
      let line = ImportLineModel(importer: importer)
      let following = Task { await line.follow() }
      #expect(await importer.start(range: Self.earlier))
      await until { line.block?.action == .tryAgain }
      #expect(try stores.imports.imports().isEmpty)
      #expect(try stores.sessionIDs().count == 2)

      let presses = (0..<2).map { _ in Task { await line.tryAgain() } }
      await until { line.block?.action == .show }
      #expect(line.block?.headline.hasPrefix("5 ") == true)
      for press in presses { press.cancel() }
      for press in presses { await press.value }
      following.cancel()

      #expect(opencode.listings.value == 2)
      #expect(try stores.imports.imports() == fresh.imports.imports())
      #expect(try stores.imports.imports().count == 1)
      #expect(try stores.all() == fresh.all())
      #expect(try stores.sessionIDs().count == sessions)
    }
  }
}

private struct Stores {
  let observations: ObservationStore
  let imports: ImportStore
  private let failing: FailingOnce

  init(path: String, failingInsert: Int? = nil) throws {
    let database = try TrackerDatabase(path: path)
    observations = ObservationStore(database: database)
    imports = ImportStore(database: database)
    failing = FailingOnce(store: observations, failingInsert: failingInsert)
  }

  func importer(_ opencode: SampleOpencode) -> HistoryImporter {
    HistoryImporter(opencode: opencode, observations: failing, imports: imports, pace: 0, now: { 86_400_000 * 3 })
  }

  func all() throws -> [Observation] { try observations.observations(ObservationQuery()).sorted { $0.id < $1.id } }
  func sessionIDs() throws -> Set<String> { Set(try all().compactMap(\.sessionID)) }
}

private struct FailingOnce: ObservationStoring {
  let store: ObservationStore
  let failingInsert: Int?
  private let inserts = SharedValue(0)

  init(store: ObservationStore, failingInsert: Int?) {
    self.store = store
    self.failingInsert = failingInsert
  }

  func insert(_ observations: [Observation], receivedAt: Int64) throws -> Int {
    inserts.update { $0 += 1 }
    if inserts.value == failingInsert { throw SampleError("the disk is full") }
    return try store.insert(observations, receivedAt: receivedAt)
  }

  func store(_ batch: SpoolBatch) throws -> Int { try store.store(batch) }
  func observations(_ query: ObservationQuery) throws -> [Observation] { try store.observations(query) }
  func spoolPosition(file: String) throws -> Int64? { try store.spoolPosition(file: file) }
  func spoolFiles() throws -> Set<String> { try store.spoolFiles() }
  func forgetSpoolFile(_ file: String) throws { try store.forgetSpoolFile(file) }
  func ingestHealth() throws -> IngestHealth { try store.ingestHealth() }
}

private struct SampleOpencode: OpencodeRunning {
  let sessions: Int
  let listings = SharedValue(0)

  func run(_ arguments: [String]) async throws -> CommandOutput {
    var items: [String] = []
    if arguments.contains("session.list") {
      listings.update { $0 += 1 }
      items = (1...sessions).map { number in
        let start = number * 3_600_000
        return #"{"id":"ses_\#(number)","title":"Sample session \#(number)","projectID":"prj_a","#
          + #""location":{"directory":"/work/client-a"},"time":{"created":\#(start),"updated":\#(start + 600_000)}}"#
      }
    } else if let session = value("sessionID", in: arguments), let number = Int(session.dropFirst(4)) {
      let start = number * 3_600_000
      switch value("type", in: arguments) {
      case "user":
        items = [#"{"id":"msg_\#(number)","type":"user","time":{"created":\#(start)},"text":"Sample prompt"}"#]
      case "idle":
        items = [
          #"{"id":"msg_\#(number)_idle","type":"idle","time":{"created":\#(start + 600_000)},"outcome":"succeeded"}"#
        ]
      default: break
      }
    }
    let page = #"{"data":[\#(items.joined(separator: ","))],"cursor":{"previous":null,"next":null}}"#
    return CommandOutput(exitCode: 0, stdout: Data(page.utf8), stderr: Data())
  }

  func version() async throws -> String { throw OpencodeError.notRunning }
  func configDirectory() async throws -> String { throw OpencodeError.notRunning }

  private func value(_ name: String, in arguments: [String]) -> String? {
    arguments.first { $0.hasPrefix("\(name)=") }.map { String($0.dropFirst(name.count + 1)) }
  }
}
