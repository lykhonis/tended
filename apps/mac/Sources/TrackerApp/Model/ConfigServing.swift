import TrackerConfig
import TrackerCore

public protocol ConfigServing: Sendable {
  func start() async throws
  func look() async throws
  var overview: ConfigOverview { get async }
  var updates: AsyncStream<ConfigOverview> { get async }
  func submit(_ document: ConfigDocument, appliesFrom: LocalDay?, versionInForce: Int?) async throws -> SubmitResult
  func undo(version: Int, versionInForce: Int) async throws -> UndoResult
  func applyFrom(version: Int, day: LocalDay) async throws -> ApplyFromResult
  func resolveConflict(keep side: ConflictSide, file: ConfigFileID) async throws -> ConflictResult
  func restoreFile(replacing file: ConfigFileID?) async throws -> RestoreResult
  func reviewCapture(through version: Int) async throws
}

extension ConfigService: ConfigServing {}
