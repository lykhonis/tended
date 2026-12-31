import Foundation
import Testing
import TrackerConfig
import TrackerCore

/// `submit`, undo, `restoreFile` and `applyFrom` in each `FileCase`.
@Suite struct ActionTests {
  private static let first = handText(rate: "100")
  private static let second = appText(sample(rate: 110))
  private static let third = appText(sample(rate: 130))
  private static let edit = handText(rate: "120")
  private static let versions = [(sample(rate: 100), first), (sample(rate: 110), second)]

  struct Case: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let file: String?
    let kept: String?
    /// The hash of the file is kept before anything is stored.
    var keepsFirst = false
  }

  private static let open: [Case] = [
    Case(testDescription: "agrees", file: second, kept: second),
    Case(testDescription: "agrees, another hash kept", file: second, kept: first, keepsFirst: true),
    Case(testDescription: "agrees, no hash kept", file: second, kept: nil, keepsFirst: true),
    Case(testDescription: "behind", file: first, kept: first),
    Case(testDescription: "missing, a write open", file: nil, kept: first),
    Case(testDescription: "missing", file: nil, kept: second),
  ]

  @Test(arguments: open)
  func submitStoresAndThenWrites(start: Case) async throws {
    let bench = try ServiceBench(Self.versions, file: start.file, kept: start.kept)
    let service = bench.service()
    bench.disk.beforeReplacing { #expect(bench.store.versions.count == 3) }
    #expect(
      try await service.submit(sample(rate: 130), appliesFrom: "2026-04-01", versionInForce: 2) == .accepted(version: 3)
    )
    let before: [MemoryStore.Write] = start.keepsFirst ? [.hash(sha(Self.second))] : []
    #expect(bench.store.writes == before + [.version(3), .hash(sha(Self.third))])
    #expect(
      bench.store.versions.last
        == StoredVersion(
          source: Self.third, document: sample(rate: 130), origin: .app, acceptedAt: TestClock.start,
          acceptedDay: today, applyFrom: "2026-04-01", fileSHA256: nil))
    #expect(bench.disk.configWrites() == [Self.third])
    #expect(bench.clock.waits.isEmpty)
    #expect(bench.disk.reads == 1)
    let overview = await service.overview
    #expect(overview.state == .current)
    #expect(overview.fileWriteFailed == false)
    #expect(overview.fileDiffersFromAppLayout == false)
    #expect(
      overview.notice
        == ConfigNotice(
          version: 3, changes: [rateChange("110", "130")], appliesFrom: "2026-04-01", undoLeavesStarter: false))
    try await service.look()
    #expect(bench.store.versions.count == 3)
    #expect(bench.disk.configWrites().count == 1)
  }

  @Test(arguments: open)
  func undoStoresAndThenWritesTheEarlierText(start: Case) async throws {
    let bench = try ServiceBench(Self.versions, file: start.file, kept: start.kept)
    let service = bench.service()
    #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.holds(.version)))
    let before: [MemoryStore.Write] = start.keepsFirst ? [.hash(sha(Self.second))] : []
    let isKept = start.kept == Self.first && !start.keepsFirst
    let after: [MemoryStore.Write] = isKept ? [] : [.hash(sha(Self.first))]
    #expect(bench.store.writes == before + [.action(version: 2, .undo, day: nil)] + after)
    // A file that is behind holds the earlier text already.
    #expect(bench.disk.configWrites() == (start.file == Self.first ? [] : [Self.first]))
    #expect(bench.disk.text() == Self.first)
    #expect(bench.store.hash == sha(Self.first))
    #expect(await service.overview.state == .current)
    #expect(await service.overview.notice == nil)
    #expect(try bench.statusText("version") == "1")
  }

  @Test(arguments: [
    (edit, second, SubmitResult.fileChanged, UndoResult.fileChanged),
    (brokenText, second, .fileChanged, .fileChanged), (edit, first, .fileConflict, .fileConflict),
    (brokenText, first, .fileConflict, .fileConflict),
  ])
  func anEditOfTheFileRefusesBoth(file: String, kept: String, submit: SubmitResult, undo: UndoResult) async throws {
    let bench = try ServiceBench(Self.versions, file: file, kept: kept)
    let service = bench.service()
    let before = await service.overview
    bench.clock.keepLooksAway()
    #expect(try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2) == submit)
    #expect(try await service.undo(version: 2, versionInForce: 2) == undo)
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.isEmpty)
    #expect(bench.disk.text() == file)
    #expect(await service.overview == before)
  }

  @Test func anInvalidFileRefusesBothOnceItWasShown() async throws {
    let bench = try ServiceBench(Self.versions, file: brokenText, kept: Self.second)
    let service = bench.service()
    try await service.look()
    bench.forgetWrites()
    #expect(try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2) == .fileInvalid)
    #expect(try await service.undo(version: 2, versionInForce: 2) == .fileInvalid)
    bench.clock.keepLooksAway()
    bench.disk.save(brokenText + "x")
    #expect(try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2) == .fileChanged)
    #expect(try await service.undo(version: 2, versionInForce: 2) == .fileChanged)
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.configWrites().isEmpty)
  }

  /// Otherwise the owner could change nothing in the app until somebody touches the file again.
  @Test func aRefusalForAnUnreadEditIsFollowedByALook() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.edit, kept: Self.second)
    let service = bench.service()
    #expect(try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2) == .fileChanged)
    await bench.settle(service)
    #expect(bench.store.versions.last?.source == Self.edit)
    #expect(try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 3) == .accepted(version: 4))
  }

  @Test func undoOfAnythingButTheLatestVersionIsRefused() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.second, kept: Self.second)
    let service = bench.service()
    for version in [1, 0, 3, -1] {
      #expect(try await service.undo(version: version, versionInForce: 2) == .notLatest)
    }
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.isEmpty)
    #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.holds(.version)))
    #expect(try await service.undo(version: 2, versionInForce: 2) == .notLatest)
  }

  @Test func undoIsRefusedWhileACorrectionNamesTheNewClient() async throws {
    let two = sample(rate: 100, second: true)
    let bench = try ServiceBench(
      [(sample(rate: 100), Self.first), (two, appText(two))], file: appText(two), kept: appText(two))
    bench.store.name(ConfigReferences(clientIDs: ["client-b"], projectIDs: [:]))
    let service = bench.service()
    #expect(try await service.undo(version: 2, versionInForce: 2) == .referenced(["client-b"]))
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.isEmpty)
    bench.store.name(ConfigReferences(clientIDs: ["client-a"], projectIDs: [:]))
    #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.holds(.version)))
    bench.disk.save(Self.edit)
    try await service.look()
    #expect(bench.store.versions.last?.document == sample(rate: 120))
  }

  @Test(arguments: [
    (second, second), (first, first), (nil, first), (edit, second), (brokenText, second), (edit, first),
  ])
  func applyFromStoresItsActionInEveryCase(file: String?, kept: String) async throws {
    let bench = try ServiceBench(Self.versions, file: file, kept: kept)
    let service = bench.service()
    bench.disk.fail([.config])
    try? await service.look()
    bench.forgetWrites()
    let before = await service.overview
    let isAccepted = file == Self.edit && kept == Self.second
    let latest = isAccepted ? 3 : 2
    #expect(try await service.applyFrom(version: latest, day: "2026-03-01") == .applied)
    #expect(try await service.applyFrom(version: latest - 1, day: "2026-02-01") == .notLatest)
    #expect(try await service.applyFrom(version: 9, day: "2026-02-01") == .notLatest)
    #expect(bench.store.writes == [.action(version: latest, .applyFrom, day: "2026-03-01")])
    #expect(bench.disk.configWrites().isEmpty)
    #expect(try bench.statusText("appliesFrom") == "2026-03-01")
    let after = await service.overview
    #expect(after.state == before.state)
    #expect(after.conflict == before.conflict)
    #expect(after.issues == before.issues)
    #expect(after.notice?.appliesFrom == (isAccepted ? "2026-03-01" : nil))
  }

  @Test func applyFromForAnUndoneVersionStoresNothing() async throws {
    let bench = try ServiceBench(Self.versions, undone: 1, file: Self.first, kept: Self.first)
    #expect(try await bench.service().applyFrom(version: 2, day: "2026-03-01") == .notLatest)
    #expect(bench.store.writes.isEmpty)
  }

  @Test(arguments: [(first, first), (nil, first), (nil, second)])
  func restoreFileWritesOverAFileThatIsBehindOrMissingWithoutAWait(file: String?, kept: String) async throws {
    let bench = try ServiceBench(Self.versions, file: file, kept: kept)
    let service = bench.service()
    #expect(try await service.restoreShownFile() == .restored(.version))
    #expect(bench.disk.configWrites() == [Self.second])
    #expect(bench.store.hash == sha(Self.second))
    #expect(bench.store.versions.count == 2)
    #expect(bench.clock.waits.isEmpty)
    #expect(await service.overview.state == .current)
  }

  @Test func restoreFileReplacesAnInvalidFileThatWasShown() async throws {
    let bench = try ServiceBench(Self.versions, file: brokenText, kept: Self.second)
    let service = bench.service()
    try await service.look()
    bench.forgetWrites()
    #expect(try await service.restoreShownFile() == .restored(.version))
    #expect(bench.disk.configWrites() == [Self.second])
    #expect(bench.store.writes.isEmpty)
    #expect(await service.overview.state == .current)
    #expect(await service.overview.issues.isEmpty)
  }

  /// The owner asked for it while looking at another text.
  @Test func restoreFileFirstShowsAnInvalidFileThatIsNew() async throws {
    let bench = try ServiceBench(Self.versions, file: brokenText, kept: Self.second)
    let service = bench.service()
    try await service.look()
    let newer = brokenText + " and more"
    bench.disk.save(newer)
    #expect(try await service.restoreShownFile() == .fileChanged)
    #expect(bench.disk.text() == newer)
    #expect(try bench.statusText("fileSHA256") == sha(newer))
    #expect(try await service.restoreShownFile() == .restored(.version))
    #expect(bench.disk.text() == Self.second)
  }

  @Test func restoreFileFirstShowsAnotherFileThatCannotBeRead() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.second, kept: Self.second)
    let service = bench.service()
    bench.disk.put(.unreadable(.tooLarge, identity(size: 5)))
    try await service.look()
    bench.disk.put(.unreadable(.tooLarge, identity(size: 6)))
    bench.forgetWrites()
    #expect(try await service.restoreShownFile() == .fileChanged)
    #expect(bench.disk.configWrites().isEmpty)
    #expect(try await service.restoreShownFile() == .restored(.version))
    #expect(bench.disk.configWrites() == [Self.second])
  }

  @Test func restoreFileAcceptsAnEdit() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.edit, kept: Self.second)
    let service = bench.service()
    #expect(try await service.restoreShownFile() == .fileChanged)
    #expect(bench.store.writes == [.version(3)])
    #expect(bench.disk.configWrites().isEmpty)
  }

  @Test(arguments: [edit, brokenText])
  func restoreFileDoesNothingInAConflict(file: String) async throws {
    let bench = try ServiceBench(Self.versions, file: file, kept: Self.first)
    let service = bench.service()
    try await service.look()
    bench.forgetWrites()
    let before = await service.overview
    #expect(try await service.restoreShownFile() == .fileChanged)
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.isEmpty)
    #expect(await service.overview == before)
  }

  @Test(arguments: [edit, brokenText])
  func restoreFileInAConflictShowsThatTheStoreWorksAgain(file: String) async throws {
    let bench = try ServiceBench(Self.versions, file: Self.second, kept: Self.first)
    let service = bench.service()
    bench.store.fail([.read])
    bench.disk.save(file)
    try? await service.look()
    #expect(await service.overview.lookProblem == .storeFailed)
    bench.store.fail([])
    #expect(try await service.restoreShownFile() == .fileChanged)
    #expect(await service.overview.lookProblem == nil)
    #expect(await service.overview.state == .conflict)
    #expect(bench.disk.text() == file)
    #expect(bench.store.writes.isEmpty)
  }

  @Test func restoreFileFindsNothingToWriteInAFileThatAgrees() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.second, kept: Self.second)
    #expect(try await bench.service().restoreShownFile() == .restored(.version))
    #expect(bench.disk.configWrites().isEmpty && bench.store.writes.isEmpty)
  }

  @Test func aRestoreThatWroteNothingIsNoFailedWriteAlthoughAnEarlierOneFailed() async throws {
    let bench = try ServiceBench(Self.versions, file: brokenText, kept: Self.second)
    let service = bench.service()
    try await service.look()
    bench.disk.fail([.config])
    #expect(try await service.restoreShownFile() == .writeFailed)
    bench.disk.save(brokenText + " and more")
    #expect(try await service.restoreShownFile() == .fileChanged)
    #expect(await service.overview.fileWriteFailed)
  }

  @Test func aDocumentThatBreaksARuleIsRefused() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.second, kept: Self.second)
    let service = bench.service()
    guard case .invalid(let issues) = try await service.submit(sample(rate: -1), appliesFrom: nil, versionInForce: 2)
    else {
      Issue.record("not refused")
      return
    }
    #expect(issues.map(\.code) == [.invalidAmount])
    #expect(try await service.submit(Config.empty, appliesFrom: nil, versionInForce: 2) != .accepted(version: 3))
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.isEmpty)
  }

  @Test func aDocumentWhoseTextWouldLoseAValueIsNeitherStoredNorWritten() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.second, kept: Self.second)
    let service = bench.service()
    try await service.look()
    bench.forgetWrites()
    let before = await service.overview
    let recording = CaptureSettings.defaults.replacing(windows: true)
    let lossy = sample(rate: 130).replacing(capture: recording)
    #expect(try await service.submit(lossy, appliesFrom: nil, versionInForce: 2) == .textWouldLoseValues)
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.isEmpty)
    #expect(await service.overview == before)
    #expect(try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2) == .accepted(version: 3))
  }

  /// Each name is allowed, but written as YAML every such character takes ten bytes.
  @Test func aDocumentWhoseTextCannotBeReadBackIsRefused() async throws {
    let bench = try ServiceBench(Self.versions, file: Self.second, kept: Self.second)
    let clients = (0..<600).map { number in
      ConfigClient(
        id: "client-\(number)", name: "\(number)" + String(repeating: "👩", count: 90), archived: false,
        terms: .defaults, projects: [], folders: [], sites: [], apps: [])
    }
    let large = ConfigDocument(
      settings: .defaults, clients: sample(rate: 110).clients + clients, ignoredFolders: [], sharedFolders: [],
      ignoredSites: [], ignoredApps: [], capture: .defaults)
    try #require(Config.validate(large, current: sample(rate: 110)).isEmpty)
    guard case .invalid(let issues) = try await bench.service().submit(large, appliesFrom: nil, versionInForce: 2)
    else {
      Issue.record("not refused")
      return
    }
    #expect(issues.map(\.code) == [.tooLarge])
    #expect(issues.map(\.mark) == [nil])
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.isEmpty)
  }
}
