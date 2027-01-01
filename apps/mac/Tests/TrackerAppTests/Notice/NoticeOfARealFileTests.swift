import Foundation
import Testing
import TrackerConfig

@testable import TrackerApp

@MainActor @Suite struct NoticeOfARealFileTests {
  private nonisolated static let broken = "version: 1\nclients: ["
  private nonisolated static let otherBroken = "version: 1\nclients: {"
  private let restoreLater = "Open this again to restore the file."
  private let undoLater = "Open this again to undo the change."
  private let bench = NoticeBench()

  private nonisolated static func rate(_ rate: Int) -> String {
    "version: 1\nclients:\n  - {id: client-a, name: Client A, currency: EUR, rate: \(rate)}\n"
  }

  /// Nothing watches the folder, so the service reads the file only when the test or a press asks for it.
  @MainActor private struct RealFile {
    let path: String
    let service: ConfigService
    let model: NoticeModel

    var text: String { get throws { try String(contentsOf: URL(filePath: path), encoding: .utf8) } }

    func save(_ text: String) throws { try Data(text.utf8).write(to: URL(filePath: path)) }
    func tell() async { model.took(await service.overview) }

    func read(_ text: String) async throws {
      try save(text)
      try await service.look()
    }

    func press() async throws { await model.act(try #require(model.words?.action)) }

    func reopen() {
      model.popoverClosed()
      model.popoverOpened()
    }
  }

  private func opened(after texts: [String], _ work: (RealFile) async throws -> Void) async throws {
    try await withTemporaryFolder { folder in
      let service = try ConfigService.real(in: folder)
      let model = NoticeModel(
        config: service, mark: bench.mark, start: bench.start, time: NoticeBench.time, isPopoverOpen: false,
        showFile: {})
      let file = RealFile(path: "\(folder)/home/config/config.yaml", service: service, model: model)
      try FileManager.default.createDirectory(
        atPath: "\(folder)/home/config", withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      for text in texts { try await file.read(text) }
      await file.tell()
      model.popoverOpened()
      try await work(file)
    }
  }

  private func expectRestoreHeldBack(_ model: NoticeModel) {
    #expect(model.words?.issue != nil && model.words?.action == nil && model.words?.heldBack == restoreLater)
    #expect(model.words?.detail == nil && model.words?.caution == nil)
  }

  @Test func aBrokenFileThatCameAfterTheUndoShowedSaysHowToRestoreIt() async throws {
    try await opened(after: [Self.rate(100), Self.rate(110)]) { file in
      #expect(file.model.words?.action == .undoing(2) && file.model.words?.heldBack == nil)
      try await file.read(Self.broken)
      await file.tell()
      expectRestoreHeldBack(file.model)
      #expect(file.model.banner == nil)
      file.reopen()
      #expect(file.model.words?.heldBack == nil)
      #expect(file.model.words?.caution == "Restoring loses the present text of the file.")
      try await file.press()
      #expect(try file.text == Self.rate(110))
    }
  }

  @Test(arguments: [true, false])
  func aRestoreOfABrokenFileThatAnotherReplacedIsRefusedAndSaid(isLookedAt: Bool) async throws {
    try await opened(after: [Self.rate(100), Self.broken]) { file in
      try file.save(Self.otherBroken)
      if isLookedAt { try await file.service.look() }
      try await file.press()
      #expect(
        file.model.banner?.explanation.text == "The file changed before it was restored. Nothing was restored.")
      expectRestoreHeldBack(file.model)
      #expect(try file.text == Self.otherBroken)
      await file.tell()
      #expect(file.model.banner != nil)
    }
  }

  @Test func aRestoreOfABrokenFileThatAValidOneReplacedIsRefusedAndSaid() async throws {
    try await opened(after: [Self.rate(100), Self.broken]) { file in
      try file.save(Self.rate(120))
      try await file.press()
      #expect(
        file.model.banner?.explanation.text == "The file changed before it was restored. Nothing was restored.")
      #expect(file.model.line == .notice && file.model.words?.heldBack == undoLater)
      #expect(try file.text == Self.rate(120))
    }
  }

  @Test func anUndoAfterANewerValueWasAcceptedIsRefusedAndSaid() async throws {
    try await opened(after: [Self.rate(100), Self.rate(110)]) { file in
      try await file.read(Self.rate(120))
      try await file.press()
      #expect(
        file.model.banner?.explanation.text == "The configuration changed again. The change was not undone.")
      #expect(file.model.words?.changes.map(\.sentence) == ["client-a, rate: 110 → 120"])
      #expect(file.model.words?.action == nil && file.model.words?.heldBack == undoLater)
      #expect(try file.text == Self.rate(120))
      file.reopen()
      #expect(file.model.banner == nil && file.model.words?.action == .undoing(3))
    }
  }

  @Test func anUndoOnABrokenFileThatWasNotReadYetIsRefusedAndSaidAlsoOnceItIsRead() async throws {
    try await opened(after: [Self.rate(100), Self.rate(110)]) { file in
      try file.save(Self.broken)
      try await file.press()
      let refusal = "The file was edited. The change was not undone."
      #expect(file.model.banner?.explanation.text == refusal)
      try await file.service.look()
      await file.tell()
      expectRestoreHeldBack(file.model)
      #expect(file.model.banner?.explanation.text == refusal)
      #expect(try file.text == Self.broken)
    }
  }
}
