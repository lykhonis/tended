import Foundation
import System
import Testing
import TrackerConfig
import TrackerCore

/// A look at the file in each `FileCase`.
@Suite struct LookTests {
  private static let first = handText(rate: "100")
  private static let second = appText(sample(rate: 110))
  private static let edit = handText(rate: "120")
  private static let versions = [(sample(rate: 100), first), (sample(rate: 110), second)]

  @Test func aFileThatAgreesWithTheHashKeptDoesNothing() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.second, kept: Self.second)
    let service = bench.service()
    try await service.look()
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.map(\.file) == [.status])
    #expect(bench.clock.waits.isEmpty)
    #expect(await service.overview.state == .current)
    #expect(await service.overview.notice == nil)
  }

  @Test(arguments: [first, nil])
  func aFileThatAgreesWithAnotherHashOnlyKeepsTheHash(kept: String?) async throws {
    let bench = try ServiceBench(Self.versions, file: Self.second, kept: kept)
    let service = bench.service()
    try await service.look()
    #expect(bench.store.writes == [.hash(sha(Self.second))])
    #expect(bench.disk.configWrites().isEmpty)
    #expect(await service.overview.state == .current)
    try await service.look()
    #expect(bench.store.writes.count == 1)
  }

  @Test func aFileThatIsBehindGetsTheTextInForceAndItsHashIsKept() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.first, kept: Self.first)
    let service = bench.service()
    try await service.look()
    #expect(bench.disk.configWrites() == [Self.second])
    #expect(bench.store.writes == [.hash(sha(Self.second))])
    #expect(bench.clock.waits.isEmpty)
    #expect(await service.overview.state == .current)
    #expect(await service.overview.fileWriteFailed == false)
  }

  @Test func aFileThatIsBehindAndCannotBeWrittenKeepsItsHash() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.first, kept: Self.first)
    bench.disk.fail([.config])
    let service = bench.service()
    try await service.look()
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.text() == Self.first)
    #expect(await service.overview.fileWriteFailed)
    #expect(await service.overview.state == .current)
    #expect(bench.failures.all.count == 1)
  }

  @Test(arguments: [first, second])
  func aMissingFileGetsTheTextInForceAfterTheWait(kept: String) async throws {
    let bench = try ServiceBench(Self.versions, file: nil, kept: kept)
    let service = bench.service()
    let seen = Seen()
    bench.clock.during(TestClock.second) { seen.add(bench.disk.text()) }
    try await service.look()
    #expect(seen.all == [nil])
    #expect(bench.clock.waits == [TestClock.second])
    #expect(bench.disk.configWrites() == [Self.second])
    #expect(bench.store.writes == (kept == Self.second ? [] : [.hash(sha(Self.second))]))
    #expect(await service.overview.state == .current)
  }

  @Test func aMissingFileThatCannotBeWrittenStaysMissing() async throws {
    let bench = try ServiceBench(Self.versions, file: nil, kept: Self.second)
    bench.disk.fail([.config])
    let service = bench.service()
    try await service.look()
    #expect(bench.store.writes.isEmpty)
    #expect(await service.overview.state == .missing)
    #expect(await service.overview.fileWriteFailed)
    #expect(try bench.statusText("state") == "missing")
    #expect(try bench.status("fileSHA256") == nil)
  }

  @Test func aFileThatASaveReplacesIsFoundAfterTheWait() async throws {
    let bench = try ServiceBench(Self.versions, file: nil, kept: Self.second)
    bench.clock.during(TestClock.second) { bench.disk.save(Self.edit) }
    try await bench.service().look()
    #expect(bench.disk.configWrites().isEmpty)
    #expect(bench.store.versions.last?.source == Self.edit)
  }

  @Test func anEditIsStoredWithItsHashInOneCall() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.edit, kept: Self.second)
    let service = bench.service()
    try await service.look()
    #expect(bench.store.writes == [.version(3)])
    #expect(
      bench.store.versions.last
        == StoredVersion(
          source: Self.edit, document: sample(rate: 120), origin: .file,
          acceptedAt: TestClock.start + 2_000, acceptedDay: today, applyFrom: nil, fileSHA256: sha(Self.edit)))
    #expect(bench.disk.configWrites().isEmpty)
    #expect(await service.overview.state == .current)
    #expect(
      await service.overview.notice
        == ConfigNotice(version: 3, changes: [rateChange("110", "120")], appliesFrom: today, undoLeavesStarter: false))
  }

  @Test(arguments: ["\u{FEFF}", ""], ["\n", "\r\n", "\r"])
  func anEditIsStoredByteForByte(start: String, lineEnd: String) async throws {
    let bench = try ServiceBench(Self.versions, file: Self.second, kept: Self.second)
    let text = start + handText(rate: "120", note: "e\u{301} ü 👩‍💻").replacingOccurrences(of: "\n", with: lineEnd)
    bench.disk.save(text)
    let service = bench.service()
    try await service.look()
    #expect(bench.store.versions.last.map { Data($0.source.utf8) } == Data(text.utf8))
    #expect(bench.store.hash == sha(text))
    _ = try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 3)
    #expect(try await service.undo(version: 4, versionInForce: 4) == .undone(.holds(.version)))
    #expect(bench.disk.content(.config) == .text(Data(text.utf8)))
  }

  @Test func anEditOfTheLayoutAloneIsStoredWithoutANotice() async throws {
    let bench = try ServiceBench(Self.versions, file: handText(rate: "110"), kept: Self.second)
    let service = bench.service()
    try await service.look()
    #expect(bench.store.writes == [.version(3)])
    #expect(await service.overview.notice == nil)
    #expect(await service.overview.fileDiffersFromAppLayout)
  }

  @Test func anInvalidFileLeavesTheVersionInForce() async throws {
    let bench = try ServiceBench(Self.versions, file: brokenText, kept: Self.second)
    let service = bench.service()
    try await service.look()
    #expect(bench.clock.waits == [TestClock.second])
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.configWrites().isEmpty)
    let overview = await service.overview
    #expect(overview.state == .invalid)
    #expect(overview.issues.map(\.code) == [.syntax])
    #expect(try bench.statusText("state") == "invalid")
    #expect(try bench.statusText("fileSHA256") == sha(brokenText))
    #expect(try bench.statusText("version") == "2")
  }

  @Test func anInvalidFileNamesAnIdentifierThatIsGone() async throws {
    let two = sample(rate: 100, second: true)
    let bench = try ServiceBench([(two, appText(two))], file: Self.first, kept: appText(two))
    let service = bench.service()
    try await service.look()
    #expect(await service.overview.issues.map(\.code) == [.removedID])
    #expect(bench.store.writes.isEmpty)
  }

  @Test func anInvalidFileThatChangesDuringTheWaitIsNotReported() async throws {
    let bench = try ServiceBench(Self.versions, file: brokenText, kept: Self.second)
    let service = bench.service()
    let states = Seen()
    bench.clock.during(TestClock.second) {
      states.add(await service.overview.state.rawValue)
      bench.disk.save(Self.edit)
    }
    bench.clock.during(TestClock.second) { states.add(await service.overview.state.rawValue) }
    try await service.look()
    #expect(states.all == ["current", "current"])
    #expect(bench.clock.waits == [TestClock.second, TestClock.second])
    #expect(bench.store.versions.last?.source == Self.edit)
    #expect(await service.overview.state == .current)
  }

  @Test func aConflictStoresAndWritesNothing() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.edit, kept: Self.first)
    let service = bench.service()
    try await service.look()
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.configWrites().isEmpty)
    #expect(bench.clock.waits.isEmpty)
    #expect(await service.overview.state == .conflict)
    #expect(
      await service.overview.conflict
        == ConfigConflict(file: .text(sha256: sha(Self.edit)), changes: [rateChange("110", "120")], issues: []))
  }

  @Test func aConflictWithAnInvalidFileIsReadTwice() async throws {
    let bench = try ServiceBench(Self.versions, file: brokenText, kept: Self.first)
    let service = bench.service()
    bench.clock.during(TestClock.second) { bench.disk.save(Self.edit) }
    try await service.look()
    #expect(bench.clock.waits == [TestClock.second])
    #expect(await service.overview.conflict?.file == .text(sha256: sha(Self.edit)))
    bench.disk.save(brokenText)
    try await service.look()
    #expect(await service.overview.conflict?.issues.map(\.code) == [.syntax])
    #expect(await service.overview.conflict?.changes.isEmpty == true)
  }

  /// The file cannot be read, so nobody knows what the owner wrote there.
  @Test(arguments: [UnreadableFile.brokenLink, .refusedLink, .notAFile, .tooLarge, .folder, .system(.permissionDenied)])
  func aFileThatCannotBeReadIsInvalidAndLeftAlone(reason: UnreadableFile) async throws {
    let bench = try ServiceBench(Self.versions, file: Self.second, kept: Self.second)
    bench.disk.put(.unreadable(reason))
    let service = bench.service()
    try await service.look()
    #expect(await service.overview.state == .invalid)
    #expect(await service.overview.issues.count == 1)
    #expect(try bench.status("fileSHA256") == nil)
    #expect(try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2) == .fileInvalid)
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.configWrites().isEmpty)
  }

  @Test func aLookThatCannotStoreTheEditThrowsAndTheNextOneStoresIt() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.edit, kept: Self.second)
    let service = bench.service()
    bench.store.fail([.appendVersion])
    await #expect(throws: StoreFailure.self) { try await service.look() }
    #expect(bench.store.writes.isEmpty)
    #expect(await service.overview.notice == nil)
    #expect(await service.overview.state == .current)
    #expect(await service.overview.lookProblem == .storeFailed)
    #expect(try bench.statusText("fileInForce") == "false")
    #expect(try bench.statusText("fileSHA256") == sha(Self.edit))
    #expect(try bench.statusText("version") == "2")
    // The edit still waits.
    _ = try await service.applyFrom(version: 2, day: "2026-04-01")
    #expect(await service.overview.lookProblem == .storeFailed)
    bench.store.fail([])
    try await service.look()
    #expect(bench.store.writes.last == .version(3))
    #expect(await service.overview.lookProblem == nil)
    #expect(try bench.statusText("fileInForce") == "true")
  }

  @Test func aLookThatCannotReadTheStoreIsShown() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.second, kept: Self.second)
    let service = bench.service()
    try await service.look()
    let before = await service.overview
    bench.store.fail([.read])
    await #expect(throws: StoreFailure.self) { try await service.look() }
    #expect(await service.overview.lookProblem == .storeFailed)
    #expect(await service.overview.state == .current)
    bench.store.fail([])
    try await service.look()
    #expect(await service.overview == before)
  }
}
