import Foundation
import Testing
import TrackerCore

@testable import TrackerConfig

/// What follows from a change of the folder, and that nothing follows from the writes of the service itself. One look
/// reads the file once, and twice when it accepts an edit.
@Suite(.timeLimit(.minutes(1))) struct FollowUpTests {
  private static let first = handText(rate: "100")
  private static let edit = handText(rate: "120")

  private func started() async throws -> (ServiceBench, ConfigService) {
    let bench = try ServiceBench([(sample(rate: 100), Self.first)], file: Self.first, kept: Self.first)
    let service = bench.service()
    try await service.start()
    await bench.settle(service)
    bench.forgetWrites()
    return (bench, service)
  }

  private func quietWaits(_ bench: ServiceBench) -> Int { bench.clock.waits.count { $0 == TestClock.quiet } }

  @Test func anEditGivesOneLookAndNothingMore() async throws {
    let (bench, service) = try await started()
    bench.disk.save(Self.edit)
    await bench.settle(service)
    #expect(quietWaits(bench) == 1)
    #expect(bench.disk.reads == 2)
    #expect(bench.store.writes == [.version(2)])
    #expect(bench.disk.writes.map(\.file) == [.status])
  }

  @Test func aWriteOfTheServiceIsFollowedByOneLookThatWritesNothing() async throws {
    let (bench, service) = try await started()
    _ = try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 1)
    let (rows, files) = (bench.store.writes, bench.disk.writes)
    await bench.settle(service)
    #expect(bench.disk.reads == 2, "one of `submit` and one of the look")
    #expect(quietWaits(bench) == 1)
    #expect(bench.store.writes == rows)
    #expect(bench.disk.writes == files)
    #expect(files.map(\.file) == [.config, .status])
  }

  @Test func changesWithoutNamesAreFollowedByOneFurtherLook() async throws {
    let (bench, service) = try await started()
    bench.disk.reportWithoutNames()
    bench.disk.save(Self.edit)
    await bench.settle(service)
    #expect(quietWaits(bench) == 2, "the second one follows the write of the status")
    #expect(bench.disk.reads == 3)
    #expect(bench.store.writes == [.version(2)])
    #expect(bench.disk.writes.map(\.file) == [.status])
  }

  @Test func aRestoredFileIsFollowedByOneLook() async throws {
    let (bench, service) = try await started()
    bench.disk.save(nil)
    await bench.settle(service)
    #expect(quietWaits(bench) == 2)
    #expect(bench.disk.reads == 3)
    #expect(bench.disk.configWrites() == [Self.first])
    #expect(bench.store.writes.isEmpty)
  }

  /// A disk that ignores letter case gives the file by the name it has there.
  @Test(arguments: ["Config.yaml", "CONFIG.YAML"])
  func theLetterCaseOfTheNameDoesNotCount(name: String) async throws {
    let (bench, service) = try await started()
    bench.disk.keepSilent(true)
    bench.disk.save(Self.edit)
    bench.disk.keepSilent(false)
    bench.disk.report([name])
    await bench.settle(service)
    #expect(bench.store.versions.count == 2)
  }

  @Test(arguments: [["status.yaml"], ["README.md", ".README.md.temporary"], ["config.yaml~"], ["old/config.yaml"]])
  func aChangeOfAnotherEntryCausesNoLook(names: Set<String>) async throws {
    let (bench, service) = try await started()
    bench.disk.report(names)
    await bench.settle(service)
    #expect(bench.disk.reads == 0)
    #expect(quietWaits(bench) == 0)
  }

  @Test func severalChangesInAShortTimeAreReadOnce() async throws {
    let (bench, service) = try await started()
    for rate in ["117", "118", "119"] {
      bench.clock.during(TestClock.quiet) {
        #expect(bench.disk.reads == 0)
        bench.disk.save(handText(rate: rate))
        await bench.disk.feed.taken()
      }
    }
    bench.disk.save(Self.edit)
    await bench.settle(service)
    #expect(quietWaits(bench) == 4)
    #expect(bench.disk.reads == 2)
    #expect(bench.store.versions.map(\.document) == [sample(rate: 100), sample(rate: 119)])
  }

  @Test func aChangeDuringALookIsReadByItAndOnceMore() async throws {
    let (bench, service) = try await started()
    let newer = handText(rate: "130")
    bench.clock.during(TestClock.second) {
      bench.disk.save(newer)
      await bench.disk.feed.taken()
    }
    bench.disk.save(Self.edit)
    await bench.settle(service)
    #expect(quietWaits(bench) == 2)
    #expect(bench.disk.reads == 4)
    #expect(bench.store.versions.map(\.source) == [Self.first, newer])
  }

  @Test func aLookThatFailsIsReportedAndTheNextChangeIsRead() async throws {
    let (bench, service) = try await started()
    bench.store.fail([.appendVersion])
    bench.disk.save(Self.edit)
    await bench.settle(service)
    #expect(bench.failures.all.count == 1)
    #expect(quietWaits(bench) == 1)
    #expect(bench.store.versions.count == 1)
    bench.store.fail([])
    bench.disk.save(Self.edit)
    await bench.settle(service)
    #expect(bench.store.versions.count == 2)
  }

  /// The look could not read the store, so what is shown is still from the look before it.
  @Test func aMovedDayDoesNotHideAnEditThatWaits() async throws {
    let (bench, service) = try await started()
    let edit = handText(rate: "900")
    bench.store.fail([.read])
    bench.disk.save(edit)
    await bench.settle(service)
    #expect(await service.overview.lookProblem == .storeFailed)
    bench.store.fail([])
    bench.clock.during(TestClock.quiet) { #expect(await service.overview.lookProblem == .storeFailed) }
    #expect(try await service.applyFrom(version: 1, day: "2026-04-01") == .applied)
    await bench.settle(service)
    #expect(bench.store.versions.last?.source == edit)
    #expect(await service.overview.lookProblem == nil)
    #expect(await service.overview.notice?.version == 2)
    #expect(try bench.statusText("fileSHA256") == sha(edit))
  }

  @Test func aSecondLookWithoutAChangeWritesNoStatus() async throws {
    let (bench, service) = try await started()
    let status = bench.disk.text(.status)
    bench.clock.pass(milliseconds: 60_000)
    try await service.look()
    #expect(bench.disk.writes.isEmpty)
    #expect(bench.disk.text(.status) == status)
    let next = bench.service()
    try await next.start()
    #expect(bench.disk.writes.map(\.file) == [.status])
    #expect(bench.disk.text(.status) != status)
  }

  @Test func anUpdateHoldsWhatChanged() async throws {
    let (bench, service) = try await started()
    var updates = await service.updates.makeAsyncIterator()
    _ = await updates.next()
    bench.disk.save(Self.edit)
    await bench.settle(service)
    let update = await updates.next()
    #expect(update?.notice?.version == 2)
    #expect(update == (await service.overview))
  }

  @Test func eachListenerGetsThePresentOverviewAndEveryUpdate() async throws {
    let (bench, service) = try await started()
    var first = await service.updates.makeAsyncIterator()
    var second = await service.updates.makeAsyncIterator()
    #expect(await first.next()?.versionInForce == 1)
    #expect(await second.next()?.versionInForce == 1)
    for version in 2...4 {
      bench.disk.save(handText(rate: "\(100 + version)"))
      await bench.settle(service)
      #expect(await first.next()?.versionInForce == version)
      #expect(await second.next()?.versionInForce == version)
    }
    var late = await service.updates.makeAsyncIterator()
    #expect(await late.next() == (await service.overview))
  }

  @Test func aListenerThatIsCancelledEndsNothingForAnother() async throws {
    let (bench, service) = try await started()
    let cancelled = await service.updates
    var other = await service.updates.makeAsyncIterator()
    #expect(await other.next()?.versionInForce == 1)
    let listening = Task { for await _ in cancelled {} }
    listening.cancel()
    await listening.value
    bench.disk.save(Self.edit)
    await bench.settle(service)
    #expect(await other.next()?.versionInForce == 2)
    // The one that is gone is forgotten.
    while await service.listeners.count > 1 { await Task.yield() }
  }

  @Test func theUpdatesAreEmptyAfterALookThatChangedNothing() async throws {
    let bench = try ServiceBench([(sample(rate: 100), Self.first)], file: Self.first, kept: Self.first)
    func updates() async throws -> AsyncStream<ConfigOverview> {
      let service = bench.service()
      try await service.look()
      let updates = await service.updates
      var iterator = updates.makeAsyncIterator()
      #expect(await iterator.next()?.fileDiffersFromAppLayout == true)
      try await service.look()
      _ = try await service.undo(version: 7, versionInForce: 7)
      _ = try await service.restoreShownFile()
      return updates
    }
    // The stream ends with the service, so whatever it still held would come now.
    for await update in try await updates() { Issue.record("\(update)") }
  }
}
