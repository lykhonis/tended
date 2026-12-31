import TrackerConfig
import TrackerCore

public protocol ConfigServing: Sendable {
  func start() async throws
  func look() async throws
  var overview: ConfigOverview { get async }
  var updates: AsyncStream<ConfigOverview> { get async }
  func submit(_ document: ConfigDocument, appliesFrom: LocalDay?) async throws -> SubmitResult
  func undo(version: Int) async throws -> UndoResult
  func applyFrom(version: Int, day: LocalDay) async throws -> ApplyFromResult
  func resolveConflict(keep side: ConflictSide, fileSHA256: String) async throws -> ConflictResult
  func restoreFile() async throws -> RestoreResult
}

extension ConfigService: ConfigServing {}
