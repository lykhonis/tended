import Foundation
import Testing
import TrackerCore
import TrackerStore

@testable import TrackerConfig

@Suite struct UndoLeavesStarterTests {
  private let root: TemporaryFolder
  private let service: ConfigService

  init() throws {
    root = try TemporaryFolder()
    service = ConfigService(
      store: ConfigStore(database: try TrackerDatabase(path: "\(root.path)/tracker.sqlite")),
      files: SystemConfigFiles(folder: "\(root.path)/example", applicationSupport: "\(root.path)/support"),
      productName: "Example", now: { TestClock.start }, timeZone: { .gmt },
      wait: { if $0 == TestClock.quiet { throw CancellationError() } }, onFailure: { _ in })
  }

  private var file: String {
    get throws { try root.text("example/config.yaml") }
  }

  private func write(_ text: String) throws {
    try FileManager.default.createDirectory(atPath: "\(root.path)/example", withIntermediateDirectories: true)
    try root.write(text, to: "example/config.yaml")
  }

  private func save(_ text: String) async throws {
    try write(text)
    try await service.look()
  }

  private func undoOfTheNotice(_ version: Int, leavesStarter: Bool) async throws {
    let notice = try #require(await service.overview.notice)
    #expect(notice.version == version && notice.undoLeavesStarter == leavesStarter)
    #expect(
      try await service.undo(version: version, versionInForce: version)
        == .undone(.holds(leavesStarter ? .starter : .version)))
    #expect(try (file == emptyText) == leavesStarter)
  }

  @Test func theUndoOfAFileThatWasThereBeforeTheFirstStartLeavesTheStarter() async throws {
    try write(handText(rate: "100"))
    try await service.start()
    try await undoOfTheNotice(1, leavesStarter: true)
    #expect(await service.overview.notice == nil)
  }

  @Test func theUndoOfTheFirstEditLeavesTheStarter() async throws {
    try await service.start()
    try await save(handText(rate: "100"))
    try await undoOfTheNotice(2, leavesStarter: true)
  }

  @Test func theUndoOfALaterEditLeavesTheTextOfTheOneBefore() async throws {
    try await service.start()
    try await save(handText(rate: "100"))
    try await save(handText(rate: "110"))
    try await undoOfTheNotice(3, leavesStarter: false)
    #expect(try file == handText(rate: "100"))
    try await undoOfTheNotice(2, leavesStarter: true)
  }

  @Test func aCommentInTheStarterStaysAfterTheUndo() async throws {
    try await service.start()
    let commented = emptyText + "# a comment\n"
    try await save(commented)
    try await save(handText(rate: "100"))
    try await undoOfTheNotice(3, leavesStarter: false)
    #expect(try file == commented)
  }
}
