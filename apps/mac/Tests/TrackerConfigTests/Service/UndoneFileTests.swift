import Testing
import TrackerConfig

@Suite struct UndoneFileTests {
  private let bench: ServiceBench
  private let service: ConfigService

  init() async throws {
    bench = try ServiceBench([(sample(rate: 100), handText(rate: "100"))], file: handText(rate: "100"))
    service = bench.service()
    try await service.look()
    bench.clock.keepLooksAway()
  }

  private func undo() async throws -> UndoResult { try await service.undo(version: 1, versionInForce: 1) }

  @Test func aFileThatWasWrittenHoldsTheStarter() async throws {
    #expect(try await undo() == .undone(.holds(.starter)))
    #expect(bench.disk.text() == emptyText)
  }

  @Test func aStoreThatCannotBeReadAfterTheRowLeavesTheFileUnwritten() async throws {
    bench.store.fail([.readAfterRow])
    #expect(try await undo() == .undone(.notWritten))
    #expect(bench.disk.text() == handText(rate: "100"))
  }

  @Test func anEditBetweenTheReadAndTheRenameIsNotWrittenOver() async throws {
    bench.disk.beforeReplacing { [disk = bench.disk] in disk.save(handText(rate: "120")) }
    #expect(try await undo() == .undone(.notWritten))
    #expect(bench.disk.text() == handText(rate: "120"))
  }

  @Test func aRestoreSaysThatItWroteTheStarterAfterAWriteThatFailed() async throws {
    bench.disk.fail([.config])
    #expect(try await undo() == .undone(.notWritten))
    #expect(await service.overview.fileWriteFailed)
    bench.disk.fail([])
    #expect(try await service.restoreFile(replacing: nil) == .restored(.starter))
    #expect(bench.disk.text() == emptyText)
  }
}
