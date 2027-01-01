import Foundation
import Testing
import TrackerCore
import TrackerStore

@testable import TrackerConfig

/// The service with the real database and real files, in the order in which an owner could use it. The looks are those
/// of the test, because nothing here waits for the events of the system.
@Suite struct RealStoreTests {
  private let root: TemporaryFolder
  private let files: SystemConfigFiles

  init() throws {
    root = try TemporaryFolder()
    files = SystemConfigFiles(folder: "\(root.path)/example", applicationSupport: "\(root.path)/support")
  }

  /// As after a start of the app: the database is opened anew.
  private func start() async throws -> (ConfigStore, ConfigService) {
    let store = ConfigStore(database: try TrackerDatabase(path: "\(root.path)/tracker.sqlite"))
    let service = ConfigService(
      store: store, files: files, productName: "Example", now: { TestClock.start }, timeZone: { .gmt },
      wait: { if $0 == TestClock.quiet { throw CancellationError() } }, onFailure: { _ in })
    try await service.start()
    return (store, service)
  }

  private func save(_ text: String, _ service: ConfigService) async throws {
    try root.write(text, to: "example/config.yaml")
    try await service.look()
  }

  private func file() throws -> String { try root.text("example/config.yaml") }

  private func expectRates(_ expected: KeyValuePairs<LocalDay, Decimal?>, _ history: ConfigHistory) {
    for (day, expected) in expected { #expect(rate(in: history, on: day) == expected, "\(day)") }
  }

  @Test func onlyTheInvalidTextThatWasShownIsReplaced() async throws {
    let (_, service) = try await start()
    try await save(brokenText, service)
    let shown = await service.overview.invalidFile
    #expect(shown == .text(sha256: sha(brokenText)))
    let newer = brokenText + " and more"
    try await save(newer, service)
    for press in [shown, nil] {
      #expect(try await service.restoreFile(replacing: press) == .fileChanged)
      #expect(try file() == newer)
    }
    #expect(try await service.restoreFile(replacing: .text(sha256: sha(newer))) == .restored(.starter))
    #expect(try file() == emptyText)
    #expect(await service.overview.invalidFile == nil)
  }

  enum Unreadable: CaseIterable {
    case linkToNothing, otherLinkToNothing, large, otherLarge

    func put(at path: String) throws {
      try? FileManager.default.removeItem(atPath: path)
      switch self {
      case .linkToNothing: try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: "nothing")
      case .otherLinkToNothing: try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: "nowhere")
      case .large: try Data(repeating: 97, count: 5 << 20).write(to: URL(filePath: path))
      case .otherLarge: try Data(repeating: 98, count: 5 << 20).write(to: URL(filePath: path))
      }
    }
  }

  @Test(
    arguments: [
      (Unreadable.linkToNothing, Unreadable.large), (.large, .otherLarge), (.linkToNothing, .otherLinkToNothing),
      (.large, .linkToNothing),
    ], [true, false])
  func aFileThatCannotBeReadIsReplacedOnlyWhenItWasShown(files: (Unreadable, Unreadable), isLookedAt: Bool)
    async throws
  {
    let (_, service) = try await start()
    let path = "\(root.path)/example/config.yaml"
    try files.0.put(at: path)
    try await service.look()
    let shown = await service.overview.invalidFile
    try files.1.put(at: path)
    let newer = self.files.read(.config)
    if isLookedAt { try await service.look() }
    #expect(try await service.restoreFile(replacing: shown) == .fileChanged)
    #expect(self.files.read(.config) == newer)
    #expect(try await service.restoreShownFile() == .restored(.starter))
    #expect(try file() == emptyText)
  }

  @Test func changesOfTheOwnerAndOfTheAppAreStoredMovedUndoneAndFoundAgain() async throws {
    var (store, service) = try await start()
    #expect(try file() == emptyText)
    #expect(await service.overview.versionInForce == 1)

    let hand = handText(rate: "100")
    try await save(hand, service)
    #expect(await service.overview.notice?.version == 2)
    #expect(try store.configSource(version: 2) == hand)
    #expect(try store.configFileHash() == sha(hand))

    #expect(
      try await service.submit(sample(rate: 130), appliesFrom: "2026-05-10", versionInForce: 2) == .accepted(version: 3)
    )
    let app = appText(sample(rate: 130))
    #expect(try file() == app)
    expectRates(
      ["2026-05-03": nil, "2026-05-04": 100, "2026-05-09": 100, "2026-05-10": 130], try store.configHistory())

    let comment = app + "# a comment\n"
    try await save(comment, service)
    #expect(await service.overview.versionInForce == 4)
    #expect(await service.overview.notice?.version == 3)

    for day in ["2026-04-01", "2026-05-04", "2026-06-01"] {
      let preview = try store.configHistory().movingLatestChange(to: day)
      #expect(try await service.applyFrom(version: 3, day: day) == .applied)
      #expect(try store.configHistory() == preview)
      #expect(await service.overview.notice?.appliesFrom == day)
    }
    expectRates(["2026-05-04": 100, "2026-05-31": 100, "2026-06-01": 130], try store.configHistory())
    #expect(try await service.applyFrom(version: 4, day: "2026-05-01") == .notLatest)
    #expect(try await service.applyFrom(version: 3, day: "2026-02-30") == .noSuchDay)
    #expect(try file() == comment)

    let effect = try store.configHistory().withoutLatestChange()
    for (version, text) in [(4, app), (3, hand)] {
      #expect(await service.overview.versionInForce == version)
      #expect(try await service.undo(version: version, versionInForce: version) == .undone(.holds(.version)))
      #expect(try file() == text)
    }
    #expect(try store.configHistory() == effect)
    #expect(await service.overview.notice?.version == 2)

    let stored = try store.configHistory()
    (store, service) = try await start()
    #expect(try store.configHistory() == stored)
    #expect(try file() == hand)
    #expect(await service.overview.versionInForce == 2)
    #expect(await service.overview.notice == nil)
    #expect(await service.overview.state == .current)
    try await save(handText(rate: "140"), service)
    #expect(await service.overview.notice?.version == 5)
    expectRates(["2026-05-03": nil, "2026-05-04": 140], try store.configHistory())
  }
}
