import Foundation
import Testing
import TrackerConfig
import TrackerCore

/// The app holds a change that the file does not have, and the file was edited: once after a `submit`, once after an
/// undo.
@Suite struct ConflictTests {
  enum Open: CaseIterable { case submit, undo }

  private static let edit = handText(rate: "120", folder: "/example/work")

  private struct Setup {
    let bench: ServiceBench
    let service: ConfigService
    /// The text the file held last, and the one in force.
    let kept: String
    let inForce: String
    let rate: String
    let version: Int
  }

  private func conflict(_ open: Open, file: String = edit) async throws -> Setup {
    let (first, second) = (handText(rate: "100"), appText(sample(rate: 110)))
    let bench = try ServiceBench([(sample(rate: 100), first)], file: first, kept: first)
    let service = bench.service()
    if open == .undo { _ = try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1) }
    bench.disk.fail([.config])
    switch open {
    case .submit:
      #expect(try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1) == .accepted(version: 2))
    case .undo: #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.notWritten))
    }
    bench.disk.fail([])
    bench.disk.save(file)
    try await service.look()
    bench.forgetWrites()
    return open == .submit
      ? Setup(bench: bench, service: service, kept: first, inForce: second, rate: "110", version: 2)
      : Setup(bench: bench, service: service, kept: second, inForce: first, rate: "100", version: 1)
  }

  private func changes(_ setup: Setup) -> [ConfigChange] {
    let path = "/clients/client-a/folders/~1example~1work/path"
    return [rateChange(setup.rate, "120"), ConfigChange(path: path, before: nil, after: "/example/work")]
  }

  private func expectConflict(_ setup: Setup, _ service: ConfigService) async throws {
    let overview = await service.overview
    #expect(overview.state == .conflict)
    #expect(
      overview.conflict == ConfigConflict(file: .text(sha256: sha(Self.edit)), changes: changes(setup), issues: []))
    #expect(setup.bench.disk.text() == Self.edit)
    #expect(try setup.bench.store.connection(Power()).configHistory().inForce?.version == setup.version)
    #expect(try setup.bench.statusText("state") == "conflict")
    #expect(try setup.bench.statusText("fileSHA256") == sha(Self.edit))
    #expect(try setup.bench.statusChanges("conflict") == changes(setup))
  }

  @Test(arguments: Open.allCases)
  func nothingIsAcceptedOrWrittenUntilTheOwnerChooses(open: Open) async throws {
    let setup = try await conflict(open)
    let (bench, service) = (setup.bench, setup.service)
    try await expectConflict(setup, service)
    #expect(try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2) == .fileConflict)
    #expect(try await service.undo(version: setup.version, versionInForce: setup.version) == .fileConflict)
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.isEmpty)
    #expect(try await service.applyFrom(version: setup.version, day: "2026-03-01") == .applied)
    #expect(bench.store.writes == [.action(version: setup.version, .applyFrom, day: "2026-03-01")])
    let next = bench.service()
    try await next.start()
    try await expectConflict(setup, next)
    #expect(bench.store.versions.count == 2)
  }

  @Test(arguments: Open.allCases)
  func aFurtherEditIsDecidedAnew(open: Open) async throws {
    var setup = try await conflict(open)
    setup.bench.disk.save(setup.inForce)
    try await setup.service.look()
    #expect(await setup.service.overview.state == .current)
    #expect(await setup.service.overview.conflict == nil)
    #expect(await setup.service.overview.fileWriteFailed == false)
    #expect(setup.bench.store.writes == [.hash(sha(setup.inForce))])
    #expect(setup.bench.disk.configWrites().isEmpty)

    setup = try await conflict(open)
    setup.bench.disk.save(setup.kept)
    try await setup.service.look()
    #expect(setup.bench.disk.configWrites() == [setup.inForce])
    #expect(setup.bench.store.versions.count == 2)
    #expect(await setup.service.overview.state == .current)

    setup = try await conflict(open)
    let third = handText(rate: "140")
    setup.bench.disk.save(third)
    try await setup.service.look()
    #expect(
      await setup.service.overview.conflict
        == ConfigConflict(file: .text(sha256: sha(third)), changes: [rateChange(setup.rate, "140")], issues: []))
    #expect(setup.bench.store.writes.isEmpty)
  }

  @Test(arguments: Open.allCases)
  func useFileStoresOneVersion(open: Open) async throws {
    let setup = try await conflict(open)
    let (bench, service) = (setup.bench, setup.service)
    let earlier = bench.store.versions
    #expect(try await service.resolveConflict(keep: .file, file: .text(sha256: sha(Self.edit))) == .resolved)
    #expect(bench.store.writes == [.version(3)])
    #expect(Array(bench.store.versions.dropLast()) == earlier)
    let stored = try #require(bench.store.versions.last)
    #expect(stored.source == Self.edit)
    #expect(stored.origin == .file)
    #expect(stored.acceptedDay == today)
    #expect(stored.applyFrom == nil)
    #expect(stored.fileSHA256 == sha(Self.edit))
    #expect(bench.disk.configWrites().isEmpty)
    let overview = await service.overview
    #expect(overview.state == .current)
    #expect(overview.conflict == nil)
    #expect(overview.fileWriteFailed == false)
    #expect(
      overview.notice == ConfigNotice(version: 3, changes: changes(setup), appliesFrom: today, undoLeavesStarter: false)
    )
  }

  @Test(arguments: Open.allCases)
  func useAppVersionWritesTheTextInForce(open: Open) async throws {
    let setup = try await conflict(open)
    #expect(try await setup.service.resolveConflict(keep: .app, file: .text(sha256: sha(Self.edit))) == .resolved)
    #expect(setup.bench.disk.configWrites() == [setup.inForce])
    #expect(setup.bench.store.writes == [.hash(sha(setup.inForce))])
    #expect(await setup.service.overview.state == .current)
    #expect(await setup.service.overview.fileWriteFailed == false)
  }

  @Test(arguments: [ConflictSide.file, .app])
  func aChoiceForAnotherTextDoesNothing(side: ConflictSide) async throws {
    let setup = try await conflict(.submit)
    #expect(try await setup.service.resolveConflict(keep: side, file: .text(sha256: sha("other"))) == .fileChanged)
    let newer = Self.edit + "# more\n"
    setup.bench.disk.save(newer)
    #expect(try await setup.service.resolveConflict(keep: side, file: .text(sha256: sha(Self.edit))) == .fileChanged)
    #expect(setup.bench.store.writes.isEmpty)
    #expect(setup.bench.disk.configWrites().isEmpty)
    await setup.bench.settle(setup.service)
    #expect(await setup.service.overview.conflict?.file == .text(sha256: sha(newer)))
  }

  @Test(arguments: [ConflictSide.file, .app])
  func aChoiceWithoutAConflictDoesNothing(side: ConflictSide) async throws {
    let text = handText(rate: "100")
    let bench = try ServiceBench([(sample(rate: 100), text)], file: Self.edit, kept: text)
    bench.clock.keepLooksAway()
    #expect(
      try await bench.service().resolveConflict(keep: side, file: .text(sha256: sha(Self.edit))) == .fileChanged)
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.isEmpty)
  }

  @Test func useFileIsRefusedForAFileThatCannotBeAccepted() async throws {
    let broken = try await conflict(.submit, file: brokenText)
    #expect(await broken.service.overview.conflict?.issues.map(\.code) == [.syntax])
    #expect(try await broken.service.resolveConflict(keep: .file, file: .text(sha256: sha(brokenText))) == .fileInvalid)
    #expect(broken.bench.store.writes.isEmpty)
    #expect(await broken.service.overview.state == .conflict)
    #expect(try await broken.service.resolveConflict(keep: .app, file: .text(sha256: sha(brokenText))) == .resolved)
  }

  /// Nobody can tell what it holds, so the choice for the app is the only one left.
  @Test func aConflictWithAFileThatCannotBeReadIsNamedByItsReason() async throws {
    let setup = try await conflict(.submit)
    setup.bench.disk.put(.unreadable(.system(.permissionDenied)))
    try await setup.service.look()
    let conflict = try #require(await setup.service.overview.conflict)
    #expect(conflict.file == .unreadable(.system(.permissionDenied), nil))
    #expect(conflict.issues.count == 1)
    #expect(try await setup.service.resolveConflict(keep: .file, file: conflict.file) == .fileInvalid)
    #expect(try await setup.service.resolveConflict(keep: .app, file: conflict.file) == .resolved)
  }

  @Test func aChoiceForAnotherFileThatCannotBeReadDoesNothing() async throws {
    let setup = try await conflict(.submit)
    setup.bench.disk.put(.unreadable(.tooLarge, identity(size: 5)))
    try await setup.service.look()
    setup.bench.disk.put(.unreadable(.tooLarge, identity(size: 6)))
    #expect(
      try await setup.service.resolveConflict(keep: .app, file: .unreadable(.tooLarge, identity(size: 5)))
        == .fileChanged)
    #expect(setup.bench.disk.configWrites().isEmpty)
    await setup.bench.settle(setup.service)
    #expect(
      try await setup.service.resolveConflict(keep: .app, file: .unreadable(.tooLarge, identity(size: 6))) == .resolved)
  }

  @Test func aChoiceForAFileThatCannotBeReadIsForNoOtherThatWasLookedAtSince() async throws {
    let setup = try await conflict(.submit)
    setup.bench.disk.put(.unreadable(.brokenLink, identity(size: 5)))
    try await setup.service.look()
    let shown = try #require(await setup.service.overview.conflict?.file)
    setup.bench.disk.put(.unreadable(.tooLarge, identity(size: 6)))
    try await setup.service.look()
    #expect(try await setup.service.resolveConflict(keep: .app, file: shown) == .fileChanged)
    #expect(setup.bench.disk.configWrites().isEmpty)
  }

  @Test func useAppVersionWithAWriteThatFailsKeepsTheConflict() async throws {
    let setup = try await conflict(.submit)
    setup.bench.disk.fail([.config])
    #expect(try await setup.service.resolveConflict(keep: .app, file: .text(sha256: sha(Self.edit))) == .writeFailed)
    try await expectConflict(setup, setup.service)
    #expect(setup.bench.store.writes.isEmpty)
  }

  @Test func useAppVersionLeavesAFileAloneThatChangesBeforeTheRename() async throws {
    let setup = try await conflict(.submit)
    let newer = Self.edit + "# more\n"
    setup.bench.disk.beforeReplacing { setup.bench.disk.save(newer) }
    #expect(try await setup.service.resolveConflict(keep: .app, file: .text(sha256: sha(Self.edit))) == .fileChanged)
    #expect(setup.bench.disk.text() == newer)
    #expect(setup.bench.store.writes.isEmpty)
    #expect(await setup.service.overview.state == .conflict)
  }

  @Test func useFileWithAStoreThatFailsThrowsAndKeepsTheConflict() async throws {
    let setup = try await conflict(.submit)
    setup.bench.store.fail([.appendVersion])
    await #expect(throws: StoreFailure.self) {
      try await setup.service.resolveConflict(keep: .file, file: .text(sha256: sha(Self.edit)))
    }
    try await expectConflict(setup, setup.service)
    #expect(setup.bench.store.versions.count == 2)
    setup.bench.store.fail([])
    #expect(try await setup.service.resolveConflict(keep: .file, file: .text(sha256: sha(Self.edit))) == .resolved)
  }

  @Test func useAppVersionWithAHashThatCannotBeKeptIsResolved() async throws {
    let setup = try await conflict(.submit)
    setup.bench.store.fail([.keepHash])
    #expect(try await setup.service.resolveConflict(keep: .app, file: .text(sha256: sha(Self.edit))) == .resolved)
    #expect(setup.bench.disk.text() == setup.inForce)
    #expect(await setup.service.overview.state == .current)
  }
}
