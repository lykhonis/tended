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
    }
    await #expect(throws: locked) { try await config.look() }
    #expect(reported.value == [locked])
    await #expect(throws: locked) { try await config.restoreFile(replacing: .broken) }
    #expect(reported.value == [locked, locked])
  }

  @Test func whatWorksIsNotReported() async throws {
    try await config.look()
    for result in [RestoreResult.restored(.version), .fileChanged, .writeFailed] {
      service.set { $0.restoreFile = { result } }
      #expect(try await config.restoreFile(replacing: .broken) == result)
    }
    #expect(
      service.calls == [.look] + Array(repeating: .restoreFile(replacing: .broken), count: 3) && reported.value.isEmpty)
  }
}
