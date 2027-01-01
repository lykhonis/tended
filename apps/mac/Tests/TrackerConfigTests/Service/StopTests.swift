import Foundation
import Testing
import TrackerConfig
import TrackerCore

/// Writes that fail, files that change while they are written, and an app that ends between two steps.
@Suite struct StopTests {
  private static let first = handText(rate: "100")
  private static let second = appText(sample(rate: 110))
  private static let edit = handText(rate: "120")

  private func bench() throws -> ServiceBench {
    try ServiceBench([(sample(rate: 100), Self.first)], file: Self.first, kept: Self.first)
  }

  private func started(_ bench: ServiceBench, _ power: Power = Power()) async throws -> ConfigService {
    let service = bench.service(power)
    try await service.start()
    await bench.settle(service)
    return service
  }

  /// The app ends right after this step of a `submit`. What the call gives is lost with the app.
  private func submit(_ bench: ServiceBench, stoppedAfter step: String) async throws {
    let power = Power()
    let service = try await started(bench, power)
    power.cut(after: step)
    _ = try? await service.submit(sample(rate: 110), appliesFrom: "2026-04-01", versionInForce: 1)
    #expect(!power.isOn)
  }

  @Test func aSubmitThatWasNotWrittenIsWrittenByTheNextStart() async throws {
    let bench = try bench()
    try await submit(bench, stoppedAfter: "store version")
    #expect(bench.disk.text() == Self.first)
    _ = try await started(bench)
    #expect(bench.disk.text() == Self.second)
    #expect(bench.store.versions.count == 2)
    #expect(bench.store.versions.last?.origin == .app)
    #expect(try bench.statusText("appliesFrom") == "2026-04-01")
    #expect(bench.store.hash == sha(Self.second))
  }

  @Test func anUndoThatWasNotWrittenIsWrittenByTheNextStart() async throws {
    let bench = try bench()
    let power = Power()
    let service = try await started(bench, power)
    #expect(try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1) == .accepted(version: 2))
    power.cut(after: "store undo")
    _ = try? await service.undo(version: 2, versionInForce: 2)
    #expect(bench.disk.text() == Self.second)
    let next = try await started(bench)
    #expect(bench.disk.text() == Self.first)
    #expect(bench.store.versions.count == 2)
    #expect(try await next.undo(version: 2, versionInForce: 2) == .notLatest)
  }

  @Test func aStopBeforeTheHashIsKeptIsMadeGood() async throws {
    let bench = try bench()
    try await submit(bench, stoppedAfter: "write config.yaml")
    #expect(bench.store.hash == sha(Self.first))
    bench.forgetWrites()
    _ = try await started(bench)
    #expect(bench.store.writes == [.hash(sha(Self.second))])
    #expect(bench.disk.configWrites().isEmpty)
  }

  @Test func anEditAfterAStopBeforeTheHashIsKeptIsAConflict() async throws {
    let bench = try bench()
    try await submit(bench, stoppedAfter: "write config.yaml")
    bench.disk.save(Self.edit)
    let next = try await started(bench)
    #expect(await next.overview.state == .conflict)
    #expect(bench.store.versions.count == 2)
  }

  /// The one put-back that nobody can see.
  @Test func theEarlierTextPutBackAfterAStopBeforeTheHashIsKeptIsWrittenOver() async throws {
    let bench = try bench()
    try await submit(bench, stoppedAfter: "write config.yaml")
    bench.disk.save(Self.first)
    _ = try await started(bench)
    #expect(bench.disk.text() == Self.second)
    #expect(bench.store.versions.count == 2)
  }

  @Test func theEarlierTextPutBackWhileNoServiceRunsIsAnEdit() async throws {
    let bench = try bench()
    let power = Power()
    let service = try await started(bench, power)
    #expect(try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1) == .accepted(version: 2))
    power.cut()
    bench.disk.save(Self.first)
    _ = try await started(bench)
    #expect(bench.store.versions.count == 3)
    #expect(bench.store.versions.last?.origin == .file)
    #expect(bench.store.versions.last?.source == Self.first)
  }

  @Test func aFailedWriteIsMadeGoodByTheNextLook() async throws {
    let bench = try bench()
    let service = try await started(bench)
    bench.disk.fail([.config])
    bench.forgetWrites()
    #expect(try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1) == .accepted(version: 2))
    #expect(await service.overview.fileWriteFailed)
    await bench.settle(service)
    #expect(bench.disk.reads == 1, "a failed write causes no look")
    bench.disk.fail([])
    try await service.look()
    #expect(bench.disk.text() == Self.second)
    #expect(bench.store.versions.count == 2)
    #expect(await service.overview.fileWriteFailed == false)
  }

  @Test func aFailedWriteIsMadeGoodByRestoreFile() async throws {
    let bench = try bench()
    let service = try await started(bench)
    bench.disk.fail([.config])
    _ = try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1)
    #expect(try await service.restoreShownFile() == .writeFailed)
    #expect(await service.overview.fileWriteFailed)
    bench.disk.fail([])
    #expect(try await service.restoreShownFile() == .restored(.version))
    #expect(bench.disk.text() == Self.second)
    #expect(await service.overview.fileWriteFailed == false)
  }

  @Test func aSecondSubmitWhileTheFirstWriteIsOpenIsWrittenOnce() async throws {
    let bench = try bench()
    let service = try await started(bench)
    bench.disk.fail([.config])
    _ = try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1)
    bench.disk.fail([])
    #expect(try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2) == .accepted(version: 3))
    #expect(bench.disk.configWrites() == [appText(sample(rate: 130))])
    #expect(await service.overview.fileWriteFailed == false)
  }

  enum Action: CaseIterable { case submit, undo }

  @Test(arguments: Action.allCases)
  func aFileThatChangesBeforeTheRenameIsLeftAlone(action: Action) async throws {
    let bench = try bench()
    let service = try await started(bench)
    if action == .undo { _ = try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1) }
    await bench.settle(service)
    bench.forgetWrites()
    bench.disk.beforeReplacing { bench.disk.save(Self.edit) }
    switch action {
    case .submit:
      #expect(try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1) == .accepted(version: 2))
      #expect(bench.store.writes == [.version(2)])
    case .undo:
      #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.notWritten))
      #expect(bench.store.writes == [.action(version: 2, .undo, day: nil)])
    }
    #expect(bench.disk.text() == Self.edit)
    #expect(await service.overview.fileWriteFailed == false)
    await bench.settle(service)
    #expect(await service.overview.state == .conflict)
    #expect(bench.disk.text() == Self.edit)
    #expect(bench.store.versions.count == 2)
  }

  @Test func aLookLeavesAFileAloneThatChangesBeforeTheRename() async throws {
    let bench = try ServiceBench(
      [(sample(rate: 100), Self.first), (sample(rate: 110), Self.second)], file: Self.first, kept: Self.first)
    let service = bench.service()
    bench.disk.beforeReplacing { bench.disk.save(Self.edit) }
    try await service.look()
    #expect(bench.disk.text() == Self.edit)
    #expect(bench.store.writes.isEmpty)
    #expect(await service.overview.fileWriteFailed == false)
    await bench.settle(service)
    #expect(await service.overview.state == .conflict)
  }

  @Test func restoreFileLeavesAFileAloneThatChangesBeforeTheRename() async throws {
    let bench = try ServiceBench([(sample(rate: 100), Self.first)], file: brokenText, kept: Self.first)
    let service = bench.service()
    try await service.look()
    bench.disk.beforeReplacing { bench.disk.save(Self.edit) }
    #expect(try await service.restoreShownFile() == .fileChanged)
    #expect(bench.disk.text() == Self.edit)
    #expect(bench.store.writes.isEmpty)
  }

  /// The store fails between the row and the hash: the next look keeps it.
  @Test func aHashThatCannotBeKeptIsReportedAndKeptLater() async throws {
    let bench = try bench()
    let service = try await started(bench)
    bench.store.fail([.keepHash])
    #expect(try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1) == .accepted(version: 2))
    #expect(bench.disk.text() == Self.second)
    #expect(await service.overview.fileWriteFailed == false)
    #expect(await service.overview.state == .current)
    await bench.settle(service)
    #expect(bench.failures.all.count == 2, "one of `submit` and one of the look that its write causes")
    bench.store.fail([])
    try await service.look()
    #expect(bench.store.hash == sha(Self.second))
    bench.store.fail([.keepHash])
    #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.holds(.version)))
    bench.disk.save(nil)
    #expect(try await service.restoreShownFile() == .restored(.version))
    #expect(bench.disk.text() == Self.first)
  }

  /// Nothing may be thrown then, because the version is in force. The write of the file was not tried, so it did not
  /// fail.
  @Test func aStoreThatCannotBeReadAfterTheRowIsMadeGoodByOneLook() async throws {
    let bench = try bench()
    let service = try await started(bench)
    /// The store works again before the look that follows.
    func failOnce(_ meanwhile: @escaping @Sendable (ConfigOverview) -> Void) {
      bench.store.fail([.readAfterRow])
      bench.clock.during(TestClock.quiet) {
        meanwhile(await service.overview)
        bench.store.fail([])
      }
    }
    failOnce { #expect(!$0.fileWriteFailed) }
    #expect(try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1) == .accepted(version: 2))
    await bench.settle(service)
    #expect(bench.failures.all.count == 1)
    #expect(bench.disk.text() == Self.second)
    #expect(await service.overview.notice?.version == 2)
    #expect(try bench.statusText("version") == "2")

    failOnce { #expect($0.notice == nil, "its day is no longer true") }
    #expect(try await service.applyFrom(version: 2, day: "2026-04-01") == .applied)
    await bench.settle(service)
    #expect(await service.overview.notice?.appliesFrom == "2026-04-01")

    failOnce { #expect(!$0.fileWriteFailed) }
    #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.notWritten))
    await bench.settle(service)
    #expect(bench.disk.text() == Self.first)
    #expect(await service.overview.notice == nil)

    bench.disk.keepSilent(true)
    bench.disk.save(Self.edit)
    failOnce { #expect($0.notice == nil) }
    try await service.look()
    await bench.settle(service)
    #expect(await service.overview.notice?.version == 3)
    #expect(bench.failures.all.count == 4)
  }

  /// Nobody may read there that a rate counts which was undone, or one that was replaced.
  @Test(arguments: Action.allCases)
  func aStoreThatStaysUnreadableAfterTheRowLeavesNothingWrong(action: Action) async throws {
    let bench = try bench()
    let service = try await started(bench)
    bench.disk.save(Self.edit)
    await bench.settle(service)
    #expect(await service.overview.notice?.version == 2)
    #expect(try bench.statusText("fileInForce") == "true")
    bench.store.fail([.readAfterRow])
    switch action {
    case .submit: _ = try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 2)
    case .undo: #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.notWritten))
    }
    await bench.settle(service)
    #expect(try bench.statusText("fileInForce") == "false")
    #expect(try bench.statusText("fileSHA256") == sha(Self.edit))
    #expect(await service.overview.notice == nil)
    #expect(await service.overview.lookProblem == .storeFailed)
    bench.store.fail([])
    try await service.look()
    #expect(try bench.statusText("fileInForce") == "true")
    #expect(await service.overview.notice?.version == (action == .submit ? 3 : nil))
  }

  /// The new service has written no status yet, and the one that is there says that the text before the edit counts.
  @Test func theStatusOfAnEarlierRunDoesNotOutliveTheFirstEdit() async throws {
    let bench = try bench()
    let power = Power()
    _ = try await started(bench, power)
    power.cut()
    #expect(try bench.statusText("fileInForce") == "true")
    bench.disk.save(Self.edit)
    bench.store.fail([.readAfterRow])
    _ = try await started(bench)
    #expect(bench.store.versions.count == 2)
    #expect(try bench.statusText("fileInForce") == "false")
    #expect(try bench.statusText("fileSHA256") == sha(Self.edit))
  }

  @Test func aStoreThatStaysUnreadableAfterTheRowCausesOneLook() async throws {
    let bench = try bench()
    let service = try await started(bench)
    bench.forgetWrites()
    let waits = bench.clock.waits.count
    bench.store.fail([.readAfterRow])
    #expect(try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1) == .accepted(version: 2))
    await bench.settle(service)
    #expect(bench.clock.waits.count == waits + 1)
    #expect(bench.disk.reads == 2, "one of `submit` and one of the look")
    #expect(bench.failures.all.count == 2)
    #expect(await service.overview.lookProblem == .storeFailed)
  }
}
