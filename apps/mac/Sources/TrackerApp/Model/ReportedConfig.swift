import TrackerConfig

struct ReportedConfig: Sendable {
  let service: any ConfigServing
  var report: @Sendable (any Error) -> Void = ConfigFailureLog.report

  func look() async throws { try await reporting { try await service.look() } }
  func restoreFile() async throws { try await reporting { try await service.restoreFile() } }

  private func reporting(_ call: () async throws -> Void) async throws {
    do {
      try await call()
    } catch {
      report(error)
      throw error
    }
  }
}
