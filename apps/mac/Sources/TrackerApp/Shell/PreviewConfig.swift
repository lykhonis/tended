#if DEBUG
  import TrackerConfig
  import TrackerCore

  struct PreviewConfig: ConfigServing {
    let overview = ConfigOverview(
      state: .current, issues: [], versionInForce: 1, capture: .defaults, notice: nil, captureWidenings: [],
      conflict: nil, fileWriteFailed: false, fileDiffersFromAppLayout: false)

    var updates: AsyncStream<ConfigOverview> { AsyncStream { $0.yield(overview) } }
    func start() async throws {}
    func look() async throws {}
    func submit(
      _ document: ConfigDocument, appliesFrom: LocalDay?, versionInForce: Int?
    ) async throws -> SubmitResult { .accepted(version: 2) }
    func undo(version: Int, versionInForce: Int) async throws -> UndoResult { .undone(.holds(.version)) }
    func applyFrom(version: Int, day: LocalDay) async throws -> ApplyFromResult { .applied }
    func resolveConflict(keep side: ConflictSide, file: ConfigFileID) async throws -> ConflictResult { .resolved }
    func restoreFile(replacing file: ConfigFileID?) async throws -> RestoreResult { .restored(.version) }
    func reviewCapture(through version: Int) async throws {}
  }
#endif
