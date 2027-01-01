import Foundation
import Testing
import TrackerConfig
import TrackerCore

/// An edit counts only when a second read finds the same bytes, because a file that is still being written can be valid
/// with another meaning.
@Suite struct SecondReadTests {
  private static let first = handText(rate: "100")
  private static let whole = "version: 1\nclients:\n- id: client-a\n  name: Client A\n  currency: EUR\n  rate: 62.50\n"
  /// Valid, with a rate of 6.
  private static let part = String(whole.dropLast("2.50\n".count))

  private func bench(file: String? = part) throws -> ServiceBench {
    try ServiceBench([(sample(rate: 100), Self.first)], file: file, kept: Self.first)
  }

  @Test func aPartOfTheFileIsValidWithAnotherMeaning() throws {
    #expect(try document(read(Self.part)) == sample(rate: 6))
    #expect(try document(read(Self.whole)) == sample(rate: 62.5))
  }

  @Test(arguments: [false, true])
  func aFileThatGrowsBetweenTheReadsIsAcceptedWhole(atStart: Bool) async throws {
    let bench = try bench()
    let service = bench.service()
    bench.clock.during(TestClock.second) { bench.disk.save(Self.whole) }
    if atStart { try await service.start() } else { try await service.look() }
    #expect(bench.store.writes == [.version(2)])
    #expect(bench.store.versions.last?.document == sample(rate: 62.5))
    guard !atStart else { return }
    #expect(bench.clock.waits == [TestClock.second, TestClock.second])
    #expect(bench.clock.now - TestClock.start < 5_000)
  }

  @Test func nothingChangesBeforeTheSecondRead() async throws {
    let bench = try bench(file: Self.whole)
    let service = bench.service()
    let before = await service.overview
    bench.clock.during(TestClock.second) {
      #expect(bench.store.writes.isEmpty)
      #expect(bench.disk.writes.isEmpty)
      #expect(await service.overview == before)
    }
    try await service.look()
    #expect(bench.disk.reads == 2)
    #expect(bench.store.writes == [.version(2)])
  }

  @Test func aFileThatChangesAtEachReadIsAcceptedOnlyWhenItRests() async throws {
    let bench = try bench()
    for rate in 1...3 {
      bench.clock.during(TestClock.second) {
        #expect(bench.store.writes.isEmpty)
        bench.disk.save(handText(rate: "\(rate)"))
      }
    }
    try await bench.service().look()
    #expect(bench.store.writes == [.version(2)])
    #expect(bench.store.versions.last?.document == sample(rate: 3))
    #expect(bench.disk.reads == 5)
  }

  /// A program that never stops writing must not keep the app from starting.
  @Test(arguments: [false, true])
  func aLookEndsAlthoughTheFileKeepsChanging(isInvalid: Bool) async throws {
    let bench = try bench()
    for number in 1...4 {
      bench.clock.during(TestClock.second) {
        bench.disk.keepSilent(true)
        bench.disk.save((isInvalid ? brokenText : Self.first) + "# \(number)")
      }
    }
    let service = bench.service()
    try await service.start()
    #expect(bench.clock.waits == Array(repeating: TestClock.second, count: 4))
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.configWrites().isEmpty)
    let overview = await service.overview
    #expect(overview.lookProblem == .fileKeepsChanging)
    #expect(overview.state == .current)
    #expect(overview.issues.isEmpty, "they could be those of a part")
    #expect(try bench.statusText("fileInForce") == "false")
    let text = try #require(bench.disk.text())
    #expect(try bench.statusText("fileSHA256") == sha(text))

    bench.disk.keepSilent(false)
    bench.disk.save(Self.whole)
    await bench.settle(service)
    #expect(bench.store.versions.last?.source == Self.whole)
    #expect(await service.overview.lookProblem == nil)
  }

  @Test func aRestoreLeavesAFileAloneThatKeepsChanging() async throws {
    let bench = try bench(file: brokenText)
    let service = bench.service()
    for number in 1...4 {
      bench.clock.during(TestClock.second) { bench.disk.save(brokenText + "\(number)") }
    }
    try await service.look()
    #expect(try await service.restoreShownFile() == .fileChanged)
    #expect(bench.disk.configWrites().isEmpty)
    #expect(await service.overview.state == .invalid)
  }

  @Test func aConflictIsShownAlthoughTheFileKeepsChanging() async throws {
    let first = Self.first
    let bench = try ServiceBench(
      [(sample(rate: 100), first), (sample(rate: 110), appText(sample(rate: 110)))], file: brokenText, kept: first)
    for number in 1...4 {
      bench.clock.during(TestClock.second) { bench.disk.save(brokenText + "\(number)") }
    }
    let service = bench.service()
    try await service.look()
    #expect(await service.overview.state == .conflict)
    #expect(await service.overview.lookProblem == .fileKeepsChanging)
  }

  @Test func aFileThatDisappearsBetweenTheReadsIsRestored() async throws {
    let bench = try bench()
    bench.clock.during(TestClock.second) { bench.disk.save(nil) }
    let service = bench.service()
    try await service.look()
    #expect(bench.store.versions.count == 1)
    #expect(bench.disk.text() == Self.first)
    #expect(await service.overview.state == .current)
  }

  @Test func aFileThatGoesBackBetweenTheReadsIsNoEdit() async throws {
    let bench = try bench()
    bench.clock.during(TestClock.second) { bench.disk.save(Self.first) }
    try await bench.service().look()
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.configWrites().isEmpty)
  }

  @Test func restoreFileReadsAnEditTwiceToo() async throws {
    let bench = try bench()
    bench.clock.during(TestClock.second) { bench.disk.save(Self.whole) }
    #expect(try await bench.service().restoreShownFile() == .fileChanged)
    #expect(bench.store.versions.last?.document == sample(rate: 62.5))
    #expect(bench.store.versions.count == 2)
  }

  /// From the save to the version, as the guide promises.
  @Test func anEditIsAcceptedWithinFiveSeconds() async throws {
    let bench = try bench(file: Self.first)
    let service = bench.service()
    try await service.start()
    await bench.settle(service)
    let saved = bench.clock.now
    bench.disk.save(Self.whole)
    await bench.settle(service)
    #expect(bench.store.versions.count == 2)
    #expect(try #require(bench.store.versions.last).acceptedAt - saved < 3_000)
  }
}
