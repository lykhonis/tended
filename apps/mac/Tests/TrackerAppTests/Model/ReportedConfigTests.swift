import Testing
import TrackerConfig

@testable import TrackerApp

@Suite struct ReportedConfigTests {
  private let service = FakeConfigService()
  private let reported = SharedValue<[SampleError]>([])
  private let locked = SampleError("the store is locked")

  private var config: ReportedConfig {
    ReportedConfig(service: service) { [reported] error in
      if let error = error as? SampleError { reported.update { $0.append(error) } }
    }
  }

  @Test func whatFailsIsReportedAndThrown() async {
    service.set { [locked] in
      $0.look = { throw locked }
      $0.restoreFile = { throw locked }
      $0.undo = { throw locked }
      $0.reviewCapture = { throw locked }
    }
    await #expect(throws: locked) { try await config.look() }
    #expect(reported.value == [locked])
    await #expect(throws: locked) { try await config.restoreFile(replacing: .broken) }
    #expect(reported.value == [locked, locked])
    await #expect(throws: locked) { try await config.undo(version: 2, versionInForce: 2) }
    #expect(reported.value == [locked, locked, locked])
    await #expect(throws: locked) { try await config.reviewCapture(through: 5) }
    #expect(reported.value == [locked, locked, locked, locked])
  }

  @Test func whatWorksIsNotReported() async throws {
    try await config.look()
    for result in [RestoreResult.restored(.version), .fileChanged, .writeFailed] {
      service.set { $0.restoreFile = { result } }
      #expect(try await config.restoreFile(replacing: .broken) == result)
    }
    #expect(try await config.undo(version: 2, versionInForce: 3) == .undone(.holds(.version)))
    try await config.reviewCapture(through: 5)
    let calls = [FakeConfigService.Call.look] + Array(repeating: .restoreFile(replacing: .broken), count: 3)
    #expect(service.calls == calls + [.undo(version: 2, versionInForce: 3), .reviewCapture(through: 5)])
    #expect(reported.value.isEmpty)
  }
}
