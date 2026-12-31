import Foundation
import System
import Testing
import TrackerConfig
import TrackerCore

@Suite struct StartTests {
  private static let hand = handText(rate: "100")

  private func start(_ bench: ServiceBench, _ power: Power = Power()) async throws -> ConfigService {
    let service = bench.service(power)
    try await service.start()
    await bench.settle(service)
    return service
  }

  @Test func theFirstStartStoresTheStarterTextAndThenWritesIt() async throws {
    let bench = try ServiceBench()
    bench.disk.beforeReplacing { #expect(bench.store.versions.count == 1) }
    let service = try await start(bench)
    #expect(bench.store.writes == [.version(1), .hash(sha(emptyText))])
    let stored = try #require(bench.store.versions.first)
    #expect(stored.source == emptyText)
    #expect(stored.document == Config.empty)
    #expect(stored.origin == .app)
    #expect(stored.acceptedDay == today)
    #expect(bench.disk.configWrites() == [emptyText])
    let overview = await service.overview
    #expect(overview.state == .current)
    #expect(overview.notice == nil)
    #expect(overview.fileDiffersFromAppLayout == false)
  }

  @Test func aFirstStartThatWasStoppedIsFinishedByTheNext() async throws {
    let bench = try ServiceBench()
    let power = Power()
    power.cut(after: "store version")
    await #expect(throws: Stopped.self) { try await bench.service(power).start() }
    #expect(bench.disk.text() == nil)
    _ = try await start(bench)
    #expect(bench.disk.text() == emptyText)
    #expect(bench.store.versions.count == 1)
  }

  @Test func aFileThatIsThereBeforeAnyVersionIsAccepted() async throws {
    let bench = try ServiceBench(file: Self.hand)
    let service = try await start(bench)
    #expect(bench.store.writes == [.version(1)])
    #expect(bench.store.versions.first?.origin == .file)
    #expect(bench.store.versions.first?.source == Self.hand)
    #expect(await service.overview.notice?.changes.contains(rateChange(nil, "100")) == true)
  }

  @Test func anInvalidFileBeforeAnyVersionIsShownAndLeftAlone() async throws {
    let bench = try ServiceBench(file: brokenText)
    let service = try await start(bench)
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.text() == brokenText)
    #expect(await service.overview.state == .invalid)
    #expect(try bench.status("version") == nil)
    #expect(try bench.status("appliesFrom") == nil)
    #expect(try bench.statusChanges("changes").isEmpty)
  }

  @Test func theStarterTextWithoutAVersionIsNoEdit() async throws {
    let bench = try ServiceBench(file: emptyText)
    let service = try await start(bench)
    #expect(bench.store.writes == [.hash(sha(emptyText))])
    #expect(try await service.submit(sample(rate: 100), appliesFrom: nil, versionInForce: nil) == .accepted(version: 1))
    #expect(bench.disk.text() == appText(sample(rate: 100)))
  }

  /// The text appears between the starter version and its write.
  @Test func aFileThatAppearsDuringTheFirstStartIsAConflict() async throws {
    let bench = try ServiceBench()
    bench.clock.during(TestClock.second) { bench.disk.save(Self.hand) }
    let service = try await start(bench)
    #expect(await service.overview.state == .conflict)
    #expect(bench.disk.text() == Self.hand)
    #expect(bench.store.versions.count == 1)
  }

  @Test func theUndoOfEveryVersionWritesTheStarterText() async throws {
    let bench = try ServiceBench([(sample(rate: 100), Self.hand)], file: Self.hand, kept: Self.hand)
    #expect(try await bench.service().undo(version: 1, versionInForce: 1) == .undone(.holds(.starter)))
    #expect(bench.disk.text() == emptyText)
    #expect(bench.store.hash == sha(emptyText))
    #expect(try bench.status("version") == nil)
  }

  @Test func anUndoOfEveryVersionThatWasStoppedIsFinishedByTheNextStart() async throws {
    let bench = try ServiceBench([(sample(rate: 100), Self.hand)], file: Self.hand, kept: Self.hand)
    let power = Power()
    power.cut(after: "store undo")
    _ = try? await bench.service(power).undo(version: 1, versionInForce: 1)
    #expect(bench.disk.text() == Self.hand)
    _ = try await start(bench)
    #expect(bench.disk.text() == emptyText)
    #expect(bench.store.versions.count == 1)
  }

  @Test func anEditMadeWhileNoServiceRanAppliesFromTheDayOfTheStart() async throws {
    let edit = handText(rate: "120")
    let bench = try ServiceBench([(sample(rate: 100), Self.hand)], file: edit, kept: Self.hand)
    _ = try await start(bench)
    #expect(bench.store.versions.last?.source == edit)
    #expect(bench.store.versions.last?.acceptedDay == today)
    #expect(try bench.statusText("appliesFrom") == today)
  }

  @Test func theSchemaAndTheGuideAreWrittenOnlyWhenTheyDiffer() async throws {
    let bench = try ServiceBench([(sample(rate: 100), Self.hand)], file: Self.hand, kept: Self.hand)
    _ = try await start(bench)
    #expect(bench.disk.writes.map(\.file) == [.schema, .guide, .status])
    #expect(bench.disk.content(.schema) == .text(Config.jsonSchema()))
    let paths = bench.disk.connection(Power()).paths
    #expect(bench.disk.text(.guide) == Config.guide(paths: paths, productName: "Example"))
    bench.forgetWrites()
    _ = try await start(bench)
    #expect(bench.disk.writes.map(\.file) == [.status])
  }

  @Test func aGuideThatCannotBeWrittenIsReportedAndStopsNothing() async throws {
    let edit = handText(rate: "120")
    let bench = try ServiceBench([(sample(rate: 100), Self.hand)], file: edit, kept: Self.hand)
    bench.disk.fail([.schema, .guide, .status])
    let service = try await start(bench)
    #expect(bench.store.versions.last?.source == edit)
    #expect(bench.failures.all.count == 3)
    bench.disk.fail([])
    try await service.look()
    #expect(try bench.statusText("version") == "2")
  }

  /// Nothing is read, stored or written in a folder that may be somebody else's.
  @Test func aFolderThatCannotBeUsedStopsTheStart() async throws {
    let bench = try ServiceBench(file: Self.hand)
    bench.disk.refuseFolder(.notAFolder(path: "/example"))
    await #expect(throws: ConfigFolderError.notAFolder(path: "/example")) { try await bench.service().start() }
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.isEmpty)
    #expect(bench.disk.reads == 0)
  }

  @Test func aStoreThatFailsStopsTheStartWhichCanBeTriedAgain() async throws {
    let bench = try ServiceBench()
    let service = bench.service()
    bench.store.fail([.appendVersion])
    await #expect(throws: StoreFailure.self) { try await service.start() }
    #expect(bench.disk.configWrites().isEmpty)
    bench.store.fail([])
    bench.disk.save(Self.hand)
    await bench.settle(service)
    #expect(bench.store.versions.isEmpty, "nothing listens after a start that failed")
    try await service.start()
    #expect(bench.store.versions.map(\.source) == [Self.hand])
  }

  @Test(.timeLimit(.minutes(1))) func theFolderIsWatchedAsLongAsTheServiceExists() async throws {
    let bench = try ServiceBench()
    var service: ConfigService? = try await start(bench)
    let updates = try #require(await service?.updates)
    #expect(bench.disk.feed.isOpen)
    service = nil
    await bench.disk.feed.closed()
    #expect(!bench.disk.feed.isOpen)
    for await _ in updates {}
  }

  /// The edit comes after the first read of the start; no other event tells of it.
  @Test func anEditDuringTheStartIsNotLost() async throws {
    let bench = try ServiceBench([(sample(rate: 100), Self.hand)], file: nil, kept: Self.hand)
    let edit = handText(rate: "120")
    bench.disk.beforeReplacing { bench.disk.save(edit) }
    let service = try await start(bench)
    #expect(bench.store.versions.last?.source == edit)
    #expect(await service.overview.state == .current)
  }
}
