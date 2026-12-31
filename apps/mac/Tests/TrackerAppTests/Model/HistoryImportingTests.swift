import Testing
import TrackerCollect
import TrackerCore

@testable import TrackerApp

@Suite struct HistoryImportingTests {
  private struct StoppedOpencode: OpencodeRunning {
    func run(_ arguments: [String]) async throws -> CommandOutput { throw OpencodeError.notRunning }
    func version() async throws -> String { throw OpencodeError.notRunning }
    func configDirectory() async throws -> String { throw OpencodeError.notRunning }
  }

  @Test func theImporterGivesEveryMemberOfTheProtocol() async {
    let importer: any HistoryImporting = HistoryImporter(
      opencode: StoppedOpencode(), observations: FakeStore(), imports: PreviewRecords(), now: { 86_400_000 })
    #expect(await importer.progress == nil)
    let updates = await importer.updates
    let range = TimeRange(start: 0, end: 3_600_000)
    #expect(await importer.start(range: range))
    for await progress in updates {
      if case .failed = progress?.phase { break }
    }
    let progress = await importer.progress
    #expect(progress?.phase == .failed(.opencodeFailed, at: 86_400_000))
    #expect(progress?.range == range)
    await importer.stop()
    #expect(await importer.progress == progress)
  }
}
