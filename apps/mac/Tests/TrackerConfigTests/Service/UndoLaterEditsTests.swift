import Foundation
import Synchronization
import Testing
import TrackerConfig
import TrackerCore
import TrackerStore

@Suite struct UndoLaterEditsTests {
  private static let change = handText(rate: "110")
  private static let comment = handText(rate: "110", note: "a comment")
  private static let otherComment = handText(rate: "110", note: "another comment")
  private static let edit = handText(rate: "120")

  private static func earlier(_ count: Int) -> [(ConfigDocument, String)] {
    (0..<count).map { (sample(rate: Decimal(100 + $0)), handText(rate: "\(100 + $0)")) }
  }

  private func bench(
    comments: [String] = [comment], file: String? = nil, kept: String? = nil
  ) throws -> ServiceBench {
    let texts = [Self.change] + comments
    return try ServiceBench(
      Self.earlier(4) + texts.map { (sample(rate: 110), $0) }, file: file ?? texts.last, kept: kept ?? texts.last)
  }

  private func benchWithNewClient(kept: String? = nil) throws -> ServiceBench {
    let texts = ["by hand", "a comment"].map { handText(rate: "103", second: true, note: $0) }
    return try ServiceBench(
      Self.earlier(4) + texts.map { (sample(rate: 103, second: true), $0) }, file: texts[1], kept: kept ?? texts[1])
  }

  private func acceptedWhileRunning() async throws -> (ServiceBench, ConfigService) {
    let bench = try ServiceBench(Self.earlier(3), file: handText(rate: "102"), kept: handText(rate: "102"))
    let service = bench.service()
    for text in [handText(rate: "103"), Self.change, Self.comment] {
      bench.disk.save(text)
      try await service.look()
    }
    bench.forgetWrites()
    return (bench, service)
  }

  private func expectNothingStored(_ bench: ServiceBench, inForce: Int = 6) {
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.configWrites().isEmpty)
    #expect(bench.store.history.inForce?.version == inForce)
  }

  @Test func theChangeGoesWithTheCommentAboveItInOneCall() async throws {
    let (bench, service) = try await acceptedWhileRunning()
    #expect(try await service.undo(version: 5, versionInForce: 6) == .undone(.holds(.version)))
    #expect(bench.store.undoCalls == [[5, 6]])
    #expect(await service.overview.versionInForce == 4)
    #expect(bench.disk.text() == handText(rate: "103"))
    #expect(bench.store.hash == sha(handText(rate: "103")))
    #expect(
      await service.overview.notice
        == ConfigNotice(version: 4, changes: [rateChange("102", "103")], appliesFrom: today, undoLeavesStarter: false))
  }

  @Test func noNoticeIsLeftWhenTheChangeBeforeItIsFromAnEarlierRun() async throws {
    let bench = try bench()
    let service = bench.service()
    #expect(try await service.undo(version: 5, versionInForce: 6) == .undone(.holds(.version)))
    #expect(await service.overview.versionInForce == 4)
    #expect(await service.overview.notice == nil)
  }

  @Test func theCommentGoesAlone() async throws {
    let (bench, service) = try await acceptedWhileRunning()
    #expect(try await service.undo(version: 6, versionInForce: 6) == .undone(.holds(.version)))
    #expect(bench.store.undoCalls == [[6]])
    #expect(await service.overview.versionInForce == 5)
    #expect(await service.overview.notice?.version == 5)
    #expect(bench.disk.text() == Self.change)
  }

  @Test func noOtherVersionIsTaken() async throws {
    let bench = try bench(comments: [Self.comment, Self.otherComment])
    let service = bench.service()
    for version in [-1, 0, 4, 6, 8] {
      #expect(try await service.undo(version: version, versionInForce: 7) == .notLatest)
    }
    #expect(bench.store.undoCalls.isEmpty)
    expectNothingStored(bench, inForce: 7)
  }

  @Test func everyCommentAboveTheChangeGoesInOneCall() async throws {
    let bench = try bench(comments: [Self.comment, Self.otherComment])
    #expect(try await bench.service().undo(version: 5, versionInForce: 7) == .undone(.holds(.version)))
    #expect(bench.store.undoCalls == [[5, 6, 7]])
    #expect(bench.store.history.inForce?.version == 4)
    #expect(bench.disk.text() == handText(rate: "103"))
  }

  @Test func aCommentThatWasUndoneIsNotUndoneAgain() async throws {
    let bench = try bench(comments: [Self.comment, Self.otherComment, Self.comment])
    _ = try bench.store.connection(Power()).appendConfigUndo(versions: [6], at: 0, unlessBlocked: { _ in [] })
    bench.forgetWrites()
    #expect(try await bench.service().undo(version: 5, versionInForce: 8) == .undone(.holds(.version)))
    #expect(bench.store.undoCalls == [[5, 7, 8]])
    #expect(bench.store.history.inForce?.version == 4)
  }

  @Test func aNamedClientOfTheChangeRefusesTheUndo() async throws {
    let bench = try benchWithNewClient()
    bench.store.name(ConfigReferences(clientIDs: ["client-a", "client-b"], projectIDs: [:]))
    let service = bench.service()
    #expect(try await service.undo(version: 5, versionInForce: 6) == .referenced(["client-b"]))
    expectNothingStored(bench)
    #expect(try await service.undo(version: 6, versionInForce: 6) == .undone(.holds(.version)))
  }

  @Test func aRefusedUndoStillKeepsTheHashOfTheFile() async throws {
    let bench = try benchWithNewClient(kept: handText(rate: "103"))
    bench.store.name(ConfigReferences(clientIDs: ["client-b"], projectIDs: [:]))
    #expect(try await bench.service().undo(version: 5, versionInForce: 6) == .referenced(["client-b"]))
    #expect(bench.store.writes == [.hash(sha(bench.disk.text() ?? ""))])
  }

  @Test func aNameThatArrivesDuringTheUndoRefusesIt() async throws {
    let bench = try benchWithNewClient()
    bench.store.beforeReadingReferencesOnce {
      bench.store.name(ConfigReferences(clientIDs: ["client-b"], projectIDs: [:]))
    }
    #expect(try await bench.service().undo(version: 5, versionInForce: 6) == .referenced(["client-b"]))
    #expect(bench.store.undoCalls == [[5, 6]])
    expectNothingStored(bench)
  }

  @Test func aStoreThatFailsLeavesEverythingAsItWas() async throws {
    let bench = try bench()
    let service = bench.service()
    try await service.look()
    let before = await service.overview
    bench.forgetWrites()
    bench.store.fail([.appendAction])
    await #expect(throws: StoreFailure.self) { try await service.undo(version: 5, versionInForce: 6) }
    expectNothingStored(bench)
    #expect(bench.disk.text() == Self.comment)
    #expect(await service.overview == before)
  }

  @Test(arguments: [
    (edit, comment, UndoResult.fileChanged), (edit, change, .fileConflict), (brokenText, comment, .fileInvalid),
  ])
  func aFileThatIsNotSettledRefusesTheUndo(file: String, kept: String, result: UndoResult) async throws {
    let bench = try bench(file: file, kept: kept)
    let service = bench.service()
    bench.clock.keepLooksAway()
    if result == .fileInvalid { try await service.look() }
    #expect(try await service.undo(version: 5, versionInForce: 6) == result)
    #expect(bench.store.undoCalls.isEmpty)
    #expect(bench.disk.text() == file)
    expectNothingStored(bench)
  }
}

@Suite struct UndoLaterEditsInTheDatabaseTests {
  enum Naming: CaseIterable { case correction, pin, report }

  private let root: TemporaryFolder
  private let database: TrackerDatabase
  private let store: ConfigStore

  init() throws {
    root = try TemporaryFolder()
    database = try TrackerDatabase(path: "\(root.path)/tracker.sqlite")
    store = ConfigStore(database: database)
  }

  private func service(now: @escaping @Sendable () -> Int64 = { TestClock.start }) -> ConfigService {
    ConfigService(
      store: store,
      files: SystemConfigFiles(folder: "\(root.path)/example", applicationSupport: "\(root.path)/support"),
      productName: "Example", now: now, timeZone: { .gmt },
      wait: { if $0 == TestClock.quiet { throw CancellationError() } }, onFailure: { _ in })
  }

  private func save(_ texts: [String], _ service: ConfigService) async throws {
    for text in texts {
      try root.write(text, to: "example/config.yaml")
      try await service.look()
    }
  }

  private func name(_ client: String, by naming: Naming) throws {
    switch naming {
    case .correction:
      try CorrectionStore(database: database).add(
        Correction(
          id: "cor-1", kind: .assign, sessionID: "ses_first", startAt: nil, endAt: nil, clientID: client,
          projectID: nil, createdAt: 1, revertedAt: nil))
    case .pin:
      let pin = Observation(
        id: "pin-1", source: .manual, at: 1, sessionID: nil, data: .pinStarted(clientID: client, projectID: nil))
      _ = try ObservationStore(database: database).insert([pin], receivedAt: 1)
    case .report:
      try SnapshotStore(database: database).saveSnapshot(
        ReportSnapshot(
          id: "report", clientID: client, startDay: "2026-01-01", endDay: "2026-01-31", lines: [], createdAt: 1))
    }
  }

  @Test func aCommentThatWasAcceptedAfterTheWordsWereShownRefusesTheUndo() async throws {
    let service = service()
    try await service.start()
    let comment = handText(rate: "110", note: "a comment")
    try await save([handText(rate: "100"), handText(rate: "110")], service)
    let shown = try #require(await service.overview.versionInForce)
    try await save([comment], service)
    #expect(try await service.undo(version: 3, versionInForce: shown) == .notLatest)
    #expect(try store.configHistory().inForce?.version == 4)
    #expect(try root.text("example/config.yaml") == comment)
    #expect(try await service.undo(version: 3, versionInForce: 4) == .undone(.holds(.version)))
    #expect(try root.text("example/config.yaml") == handText(rate: "100"))
  }

  @Test func aVersionThatWasAcceptedAfterTheDocumentWasMadeRefusesTheSubmit() async throws {
    let service = service()
    try await service.start()
    let (edit, app) = (handText(rate: "110"), sample(rate: 130))
    try await save([handText(rate: "100")], service)
    let shown = await service.overview.versionInForce
    try await save([edit], service)
    #expect(try await service.submit(app, appliesFrom: nil, versionInForce: shown) == .notLatest)
    #expect(try await service.submit(app, appliesFrom: nil, versionInForce: nil) == .notLatest)
    #expect(try store.configHistory().inForce?.version == 3)
    #expect(try root.text("example/config.yaml") == edit)
    #expect(try await service.submit(app, appliesFrom: nil, versionInForce: 3) == .accepted(version: 4))
    #expect(try store.configHistory().current == app)
  }

  @Test func theChangeGoesWithTheCommentAboveIt() async throws {
    let service = service()
    try await service.start()
    let first = handText(rate: "100")
    try await save([first, handText(rate: "110"), handText(rate: "110", note: "a comment")], service)
    #expect(try await service.undo(version: 3, versionInForce: 4) == .undone(.holds(.version)))
    #expect(try store.configHistory().inForce?.version == 2)
    #expect(try root.text("example/config.yaml") == first)
    #expect(await service.overview.notice?.version == 2)
  }

  /// The service asks for the time of the undo after it has read the history, so the name arrives between the two.
  @Test(arguments: Naming.allCases)
  func aNameThatArrivesDuringTheUndoRefusesIt(naming: Naming) async throws {
    let arrival = Mutex<(@Sendable () throws -> Void)?>(nil)
    let service = service(now: {
      let work = arrival.withLock { work in
        defer { work = nil }
        return work
      }
      #expect(throws: Never.self) { try work?() }
      return TestClock.start
    })
    try await service.start()
    let comment = handText(rate: "100", second: true, note: "a comment")
    try await save([handText(rate: "100"), handText(rate: "100", second: true), comment], service)
    arrival.withLock { $0 = { try name("client-b", by: naming) } }
    #expect(try await service.undo(version: 3, versionInForce: 4) == .referenced(["client-b"]))
    #expect(arrival.withLock { $0 == nil })
    #expect(try store.configHistory().inForce?.version == 4)
    #expect(try root.text("example/config.yaml") == comment)
  }
}
