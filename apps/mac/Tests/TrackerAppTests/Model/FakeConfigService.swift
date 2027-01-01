import Synchronization
import TrackerConfig
import TrackerCore

@testable import TrackerApp

extension ConfigOverview {
  static func sample(
    state: ConfigFileState = .current, issues: [ConfigIssue] = [], versionInForce: Int? = 1,
    notice: ConfigNotice? = nil, conflict: ConfigConflict? = nil, fileWriteFailed: Bool = false,
    fileDiffersFromAppLayout: Bool = false, lookProblem: ConfigLookProblem? = nil,
    invalidFile: ConfigFileID = .broken, captureWidenings: [CaptureWidening] = []
  ) -> ConfigOverview {
    ConfigOverview(
      state: state, issues: issues, versionInForce: versionInForce, capture: .defaults, notice: notice,
      captureWidenings: captureWidenings, conflict: conflict,
      fileWriteFailed: fileWriteFailed, fileDiffersFromAppLayout: fileDiffersFromAppLayout, lookProblem: lookProblem,
      invalidFile: state == .invalid ? invalidFile : nil)
  }
}

final class FakeConfigService: ConfigServing {
  enum Call: Equatable {
    case start, look
    case restoreFile(replacing: ConfigFileID?)
    case submit(ConfigDocument, appliesFrom: LocalDay?, versionInForce: Int?)
    case undo(version: Int, versionInForce: Int)
    case applyFrom(version: Int, day: LocalDay)
    case resolveConflict(keep: ConflictSide, file: ConfigFileID)
    case reviewCapture(through: Int)
  }

  struct Answers {
    var start: @Sendable () async throws -> Void = {}
    var look: @Sendable () async throws -> Void = {}
    var submit: @Sendable () async throws -> SubmitResult = { .accepted(version: 2) }
    var undo: @Sendable () async throws -> UndoResult = { .undone(.holds(.version)) }
    var applyFrom: @Sendable () async throws -> ApplyFromResult = { .applied }
    var resolveConflict: @Sendable () async throws -> ConflictResult = { .resolved }
    var restoreFile: @Sendable () async throws -> RestoreResult = { .restored(.version) }
    var reviewCapture: @Sendable () async throws -> Void = {}
  }

  private struct Shown {
    var overview: ConfigOverview
    var listeners: [AsyncStream<ConfigOverview>.Continuation] = []
  }

  private let shown: Mutex<Shown>
  private let answers = Mutex(Answers())
  private let made = Mutex<[Call]>([])

  init(_ overview: ConfigOverview = .sample()) { shown = Mutex(Shown(overview: overview)) }

  var calls: [Call] { made.withLock { $0 } }
  var streamCount: Int { shown.withLock { $0.listeners.count } }

  func set(_ change: (inout sending Answers) -> Void) { answers.withLock { change(&$0) } }

  var overview: ConfigOverview {
    get { shown.withLock { $0.overview } }
    set {
      shown.withLock {
        $0.overview = newValue
        for listener in $0.listeners { listener.yield(newValue) }
      }
    }
  }

  var updates: AsyncStream<ConfigOverview> {
    shown.withLock {
      let (updates, listener) = AsyncStream.makeStream(of: ConfigOverview.self, bufferingPolicy: .bufferingNewest(1))
      listener.yield($0.overview)
      $0.listeners.append(listener)
      return updates
    }
  }

  func start() async throws { try await answer(.start, \.start)() }
  func look() async throws { try await answer(.look, \.look)() }
  func restoreFile(replacing file: ConfigFileID?) async throws -> RestoreResult {
    try await answer(.restoreFile(replacing: file), \.restoreFile)()
  }

  func submit(
    _ document: ConfigDocument, appliesFrom: LocalDay?, versionInForce: Int?
  ) async throws -> SubmitResult {
    try await answer(
      .submit(document, appliesFrom: appliesFrom, versionInForce: versionInForce), \.submit)()
  }

  func undo(version: Int, versionInForce: Int) async throws -> UndoResult {
    try await answer(.undo(version: version, versionInForce: versionInForce), \.undo)()
  }

  func applyFrom(version: Int, day: LocalDay) async throws -> ApplyFromResult {
    try await answer(.applyFrom(version: version, day: day), \.applyFrom)()
  }

  func resolveConflict(keep side: ConflictSide, file: ConfigFileID) async throws -> ConflictResult {
    try await answer(.resolveConflict(keep: side, file: file), \.resolveConflict)()
  }

  func reviewCapture(through version: Int) async throws {
    try await answer(.reviewCapture(through: version), \.reviewCapture)()
  }

  private func answer<Result>(
    _ call: Call, _ answer: KeyPath<Answers, @Sendable () async throws -> Result>
  ) -> @Sendable () async throws -> Result {
    made.withLock { $0.append(call) }
    return answers.withLock { $0[keyPath: answer] }
  }
}
