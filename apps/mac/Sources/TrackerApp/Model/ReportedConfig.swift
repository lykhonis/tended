import TrackerConfig

struct ReportedConfig: Sendable {
  let service: any ConfigServing
  var report: @Sendable (any Error) -> Void = ConfigFailureLog.report

  func look() async throws { try await reporting { try await service.look() } }
  func restoreFile(replacing file: ConfigFileID?) async throws -> RestoreResult {
    try await reporting { try await service.restoreFile(replacing: file) }
  }

  private func reporting<Result>(_ call: () async throws -> Result) async throws -> Result {
    do {
      return try await call()
    } catch {
      report(error)
      throw error
    }
  }
}
