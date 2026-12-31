#if DEBUG
  import TrackerConfig
  import TrackerCore

  struct PreviewConfig: ConfigServing {
    let overview = ConfigOverview(
      state: .current, issues: [], versionInForce: 1, capture: .defaults, notice: nil, conflict: nil,
      fileWriteFailed: false, fileDiffersFromAppLayout: false)

    var updates: AsyncStream<ConfigOverview> { AsyncStream { $0.yield(overview) } }
    func start() async throws {}
    func look() async throws {}
    func submit(_ document: ConfigDocument, appliesFrom: LocalDay?) async throws -> SubmitResult {
      .accepted(version: 2)
    }
    func undo(version: Int) async throws -> UndoResult { .undone }
    func applyFrom(version: Int, day: LocalDay) async throws -> ApplyFromResult { .applied }
    func resolveConflict(keep side: ConflictSide, fileSHA256: String) async throws -> ConflictResult { .resolved }
    func restoreFile() async throws -> RestoreResult { .restored }
  }
#endif
