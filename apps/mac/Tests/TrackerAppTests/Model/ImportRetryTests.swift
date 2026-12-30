import Testing
import TrackerCollect
import TrackerCore

@testable import TrackerApp

@Suite struct ImportRetryTests {
  private static let range = TimeRange(start: 0, end: 86_400_000)
  private static let failed = progress(.failed(.storeFailed, at: 1))

  private static func progress(_ phase: ImportPhase, range: TimeRange = range) -> ImportProgress {
    ImportProgress(
      range: range, phase: phase, sessionsDone: 1, sessionsTotal: 2, sessionsSkipped: 0, recent: [], secondsLeft: nil)
  }

  private let importer = FakeHistoryImporter()

  @Test func theFailureTheImporterHasStartsItsRange() async {
    importer.progress = Self.failed
    #expect(await importer.retry(Self.failed) == .started)
    #expect(importer.calls == [.start(Self.range)])
  }

  @Test func aStartTheImporterRefusesIsTold() async {
    importer.progress = Self.failed
    importer.startResult.value = false
    #expect(await importer.retry(Self.failed) == .refused)
    #expect(importer.calls == [.start(Self.range)])
  }

  @Test(arguments: [
    nil, progress(.listing), progress(.reading),
    progress(.finished(ImportSummary(range: range, sessionsStored: 1, observationsStored: 1, skipped: [:]), at: 2)),
    progress(.failed(.storeFailed, at: 2)),
    progress(.failed(.storeFailed, at: 1), range: TimeRange(start: 0, end: 1)),
  ])
  func aFailureTheImporterNoLongerHasStartsNothing(present: ImportProgress?) async {
    importer.progress = present
    #expect(await importer.retry(Self.failed) == .outdated(present))
    #expect(importer.calls.isEmpty)
  }

  @Test(arguments: [progress(.listing), progress(.reading)])
  func whatDidNotFailStartsNothing(present: ImportProgress) async {
    importer.progress = present
    #expect(await importer.retry(present) == .outdated(present))
    #expect(importer.calls.isEmpty)
  }
}
