import Foundation
import Synchronization
import Testing
import TrackerConfig
import TrackerCore

/// Calls that meet in the middle of another one. A look lets others in only while it waits, and decides from everything
/// anew after each wait. No other call lets anybody in between its read and its last write.
@Suite struct MeetingTests {
  private static let first = handText(rate: "100")
  private static let second = appText(sample(rate: 110))
  private static let third = appText(sample(rate: 130))
  private static let edit = handText(rate: "120")

  private func bench(file: String?, kept: String = second) throws -> ServiceBench {
    try ServiceBench([(sample(rate: 100), Self.first), (sample(rate: 110), Self.second)], file: file, kept: kept)
  }

  private func expectAgreement(_ bench: ServiceBench, text: String, versions: Int) {
    #expect(bench.disk.text() == text)
    #expect(bench.store.hash == sha(text))
    #expect(bench.store.versions.count == versions)
  }

  @Test func aSubmitDuringTheWaitForAMissingFileIsWrittenOnce() async throws {
    let bench = try bench(file: nil)
    let service = bench.service()
    bench.clock.during(TestClock.second) {
      #expect(
        (try? await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2)) == .accepted(version: 3))
    }
    try await service.look()
    #expect(bench.disk.configWrites() == [Self.third])
    expectAgreement(bench, text: Self.third, versions: 3)
    #expect(await service.overview.state == .current)
  }

  @Test func anUndoDuringTheWaitForAMissingFileStands() async throws {
    let bench = try bench(file: nil)
    let service = bench.service()
    bench.clock.during(TestClock.second) {
      #expect((try? await service.undo(version: 2, versionInForce: 2)) == .undone(.holds(.version)))
    }
    try await service.look()
    #expect(bench.disk.configWrites() == [Self.first])
    expectAgreement(bench, text: Self.first, versions: 2)
  }

  /// The file is missing at both reads, but by then the app holds another change that it could not write.
  @Test func aSubmitThatCannotBeWrittenDuringTheWaitIsWrittenByTheLook() async throws {
    let bench = try bench(file: nil)
    let service = bench.service()
    bench.clock.during(TestClock.second) {
      bench.disk.fail([.config])
      #expect(
        (try? await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2)) == .accepted(version: 3))
      bench.disk.fail([])
    }
    try await service.look()
    expectAgreement(bench, text: Self.third, versions: 3)
    #expect(await service.overview.fileWriteFailed == false)
  }

  @Test func aSubmitOrAnUndoDuringTheWaitForAnEditIsRefused() async throws {
    let bench = try bench(file: Self.edit)
    let service = bench.service()
    bench.clock.keepLooksAway()
    bench.clock.during(TestClock.second) {
      #expect((try? await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2)) == .fileChanged)
      #expect((try? await service.undo(version: 2, versionInForce: 2)) == .fileChanged)
      #expect(bench.store.writes.isEmpty)
    }
    try await service.look()
    await bench.settle(service)
    expectAgreement(bench, text: Self.edit, versions: 3)
  }

  @Test func anApplyFromDuringTheWaitForAnEditIsForTheVersionBefore() async throws {
    let bench = try bench(file: Self.edit)
    let service = bench.service()
    bench.clock.during(TestClock.second) {
      #expect((try? await service.applyFrom(version: 2, day: "2026-03-01")) == .applied)
    }
    try await service.look()
    #expect(bench.store.writes == [.action(version: 2, .applyFrom, day: "2026-03-01"), .version(3)])
    #expect(try bench.statusText("appliesFrom") == today)
  }

  @Test func twoLooksAndARestoreAcceptAnEditOnce() async throws {
    let bench = try bench(file: Self.edit)
    let service = bench.service()
    bench.clock.during(TestClock.second) {
      try? await service.look()
      _ = try? await service.restoreShownFile()
    }
    try await service.look()
    expectAgreement(bench, text: Self.edit, versions: 3)
  }

  @Test func aRestoreDuringTheWaitForAnInvalidFileLeavesItAlone() async throws {
    let bench = try bench(file: brokenText)
    let service = bench.service()
    bench.clock.during(TestClock.second) { _ = try? await service.restoreShownFile() }
    try await service.look()
    #expect(bench.disk.text() == brokenText)
    #expect(await service.overview.state == .invalid)
  }

  /// The owner asked to replace the text that was shown when they asked, and another look shows a newer one meanwhile.
  @Test func aRestoreLeavesATextAloneThatIsShownWhileItWaits() async throws {
    let bench = try bench(file: brokenText)
    let service = bench.service()
    try await service.look()
    let newer = brokenText + " and more"
    bench.disk.save(Self.edit)
    bench.clock.during(TestClock.second) {
      bench.disk.save(newer)
      try? await service.look()
    }
    #expect(try await service.restoreShownFile() == .fileChanged)
    #expect(bench.disk.text() == newer)
    #expect(try await service.restoreShownFile() == .restored(.version))
    #expect(bench.disk.text() == Self.second)
  }

  @Test func aChoiceDuringTheWaitForAConflictStands() async throws {
    let bench = try bench(file: brokenText, kept: Self.first)
    let service = bench.service()
    try await service.look()
    bench.clock.during(TestClock.second) {
      #expect((try? await service.resolveConflict(keep: .app, file: .text(sha256: sha(brokenText)))) == .resolved)
    }
    try await service.look()
    expectAgreement(bench, text: Self.second, versions: 2)
    #expect(await service.overview.state == .current)
  }

  @Test(arguments: 0..<20)
  func ofSubmitsMadeFromTheSameVersionAtTheSameTimeOneIsStored(round: Int) async throws {
    let bench = try bench(file: Self.second)
    let service = bench.service()
    try await service.start()
    let results = try await withThrowingTaskGroup(of: SubmitResult.self) { group in
      for number in 1...8 {
        group.addTask {
          try await service.submit(sample(rate: Decimal(200 + number)), appliesFrom: nil, versionInForce: 2)
        }
      }
      return try await group.reduce(into: []) { $0.append($1) }
    }
    await bench.settle(service)
    #expect(results.count { $0 == .accepted(version: 3) } == 1 && results.count { $0 == .notLatest } == 7)
    let last = try #require(bench.store.versions.last)
    #expect(bench.disk.configWrites() == bench.store.versions.dropFirst(2).map(\.source))
    expectAgreement(bench, text: last.source, versions: 3)
  }

  /// The undo is asked for while the file of the `submit` is being written.
  @Test func anUndoDuringAWriteComesAfterIt() async throws {
    let bench = try bench(file: Self.second)
    let service = bench.service()
    let undo = Mutex<Task<UndoResult, any Error>?>(nil)
    bench.disk.beforeReplacing {
      undo.withLock { $0 = Task { try await service.undo(version: 3, versionInForce: 3) } }
      Thread.sleep(forTimeInterval: 0.05)
      #expect(!bench.store.writes.contains(.action(version: 3, .undo, day: nil)))
    }
    #expect(try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2) == .accepted(version: 3))
    #expect(try await undo.withLock { $0 }?.value == .undone(.holds(.version)))
    #expect(bench.disk.configWrites() == [Self.third, Self.second])
    expectAgreement(bench, text: Self.second, versions: 3)
  }

  @Test func theDayIsThatOfTheMomentOfAcceptance() async throws {
    let bench = try bench(file: Self.edit)
    // One second before midnight in Auckland: the second read is on the next day.
    bench.clock.pass(milliseconds: 22 * 3_600_000 + 59 * 60_000 + 59_000)
    try await bench.service().look()
    #expect(bench.store.versions.last?.acceptedDay == "2026-05-06")
  }
}
