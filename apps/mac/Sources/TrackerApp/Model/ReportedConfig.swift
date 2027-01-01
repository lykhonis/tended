import TrackerConfig

struct ReportedConfig: Sendable {
  let service: any ConfigServing
  var report: @Sendable (any Error) -> Void = ConfigFailureLog.report

  func look() async throws { try await reporting { try await service.look() } }
  func restoreFile(replacing file: ConfigFileID?) async throws -> RestoreResult {
    try await reporting { try await service.restoreFile(replacing: file) }
  }

  func undo(version: Int, versionInForce: Int) async throws -> UndoResult {
    try await reporting { try await service.undo(version: version, versionInForce: versionInForce) }
  }

  func reviewCapture(through version: Int) async throws {
    try await reporting { try await service.reviewCapture(through: version) }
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
