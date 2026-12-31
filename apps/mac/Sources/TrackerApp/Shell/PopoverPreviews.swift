#if DEBUG
  import SwiftUI
  import TrackerCollect
  import TrackerCore
  import TrackerReport
  import TrackerSetup

  private struct PreviewLoginItem: LoginItemService {
    let current: LoginItemStatus

    func status() -> LoginItemStatus { current }
    func register() throws {}
    func unregister() throws {}
    func openSettings() {}
  }

  private struct PreviewImporter: HistoryImporting {
    var progress: ImportProgress?

    var updates: AsyncStream<ImportProgress?> { AsyncStream { $0.yield(progress) } }
    func start(range: TimeRange) async -> Bool { false }
    func stop() async {}
  }

  extension ImportProgress {
    static let previewListing = preview(.listing, done: 0, total: nil)
    static let previewReading = preview(.reading, done: 312, total: 1240, secondsLeft: 180)
    static let previewFinished = preview(
      .finished(
        ImportSummary(range: previewRange, sessionsStored: 1240, observationsStored: 9000, skipped: [:]), at: 0),
      done: 1240, total: 1240)
    static let previewFailed = preview(.failed(.opencodeFailed, at: 0), done: 312, total: 1240)

    private static let previewRange = TimeRange(start: 0, end: PreviewDay.time(0))

    private static func preview(
      _ phase: ImportPhase, done: Int, total: Int?, secondsLeft: Int? = nil
    ) -> ImportProgress {
      let titles = ["Fix rounding in the checkout total", "Upgrade the date library", nil]
      let recent = titles.enumerated().map { index, title in
        ImportedSession(title: title, createdAt: PreviewDay.time(Double(-24 * (index + 30))))
      }
      return ImportProgress(
        range: previewRange, phase: phase, sessionsDone: done, sessionsTotal: total, sessionsSkipped: 0,
        recent: done == 0 ? [] : recent, secondsLeft: secondsLeft)
    }
  }

  private struct PreviewSkills: SkillInstalling {
    func plan(skillBody: String?) async throws -> InstallPlan { try await PreviewInstaller().plan() }
    func skillState(body: String) async throws -> SkillState { .installed }
  }

  struct PreviewRecords: CalculationLoading, CorrectionStoring, ImportStoring, SnapshotStoring {
    var changes: AsyncStream<Void> { AsyncStream { _ in } }
    func calculationInput(range: TimeRange, now: Int64, config: ConfigHistory?) throws -> CalculationInput {
      CalculationInput(
        observations: [], imports: [], appRuns: [], corrections: [], config: config ?? ConfigHistory(versions: []),
        range: range, now: now)
    }

    func add(_ correction: Correction) throws {}
    func add(
      _ correction: Correction, ifStoredAre known: [Correction], under config: ConfigHistory
    ) throws -> CorrectionAddResult { .added }
    func revert(correctionID: String, at: Int64) throws {}
    func corrections() throws -> [Correction] { [] }

    func recordImport(range: TimeRange, sessionIDs: Set<String>, at: Int64) throws {}
    func imports() throws -> [ImportRecord] { [] }

    func saveSnapshot(_ snapshot: ReportSnapshot) throws {}
    func snapshots(
      clientID: String, overlapping days: (start: LocalDay, end: LocalDay)
    ) throws -> [ReportSnapshot] { [] }
  }

  extension AppModel {
    static func preview(
      _ installer: PreviewInstaller = PreviewInstaller(), login: LoginItemStatus = .off,
      pane: SettingsPane = .recording, failure: (any Error)? = nil
    ) -> AppModel {
      let now: @Sendable () -> Int64 = { PreviewDay.time(PreviewStore().day.now) }
      let model = AppModel(
        name: "Tended", paths: AppPaths(bundleName: "Tended", homeDirectory: "/Users/sample"),
        build: BuildMode(isDebug: false, isInSandbox: false),
        login: LoginItemModel(service: PreviewLoginItem(current: login), isAvailable: true),
        preferences: MemoryPreferences(), menuBar: .system, wakes: AsyncStream { _ in }, now: now
      ) {
        if let failure { throw failure }
        let records = PreviewRecords()
        return AppServices(
          store: PreviewStore(), installer: installer,
          spoolStatus: { SpoolStatus(folder: .ok, liveServerWriters: 1) }, opencodeProcess: { 1 },
          activity: RecordingActivity(),
          readSpool: { try await Task.sleep(for: .seconds(3600)) },
          watchPresence: { try await Task.sleep(for: .seconds(3600)) },
          config: PreviewConfig(), calculation: records, corrections: records, imports: records, snapshots: records,
          importer: PreviewImporter(), reports: ReportService(calculation: records, snapshots: records),
          skills: PreviewSkills(),
          configPaths: ConfigPaths(
            config: "/Users/sample/.config/tended/config.yaml",
            schema: "/Users/sample/.config/tended/config.schema.json",
            status: "/Users/sample/.config/tended/status.yaml", guide: "/Users/sample/.config/tended/README.md"),
          productName: "Tended")
      }
      model.settings.pane = pane
      return model
    }
  }

  private struct PopoverPreview: View {
    let model: AppModel

    var body: some View { PopoverView(model: model, quit: {}).task { await model.start() } }
  }

  struct DayPreview: View {
    let model: HealthModel
    let sessions: SessionsModel
    let importLine: ImportLineModel

    var body: some View {
      PopoverBody(
        overview: model.overview, sessions: sessions, importLine: importLine, configNotice: nil,
        solve: { _ in }, showRecording: {}, openTimeline: {}, settings: {}, quit: {}
      )
      .task {
        await sessions.refresh()
        await model.check()
      }
    }

    init(
      _ day: PreviewDay, _ installer: PreviewInstaller = PreviewInstaller(), hasProblems: Bool = false,
      sessions: PreviewSessions = .none, importing progress: ImportProgress? = nil
    ) {
      importLine = ImportLineModel(importer: PreviewImporter(progress: progress))
      self.sessions = .preview(sessions)
      model = .preview(installer, store: PreviewStore(hasProblems: hasProblems, day: day))
    }
  }

  private struct SettingsPreview: View {
    let model: AppModel

    var body: some View { SettingsView(model: model).task { await model.start() } }
  }

  #Preview("Popover, no data") { DayPreview(.empty) }
  #Preview("Popover, first minutes") { DayPreview(.firstMinutes) }
  #Preview("Popover, day with a gap") { DayPreview(.gap) }
  #Preview("Popover, long day") { DayPreview(.long) }
  #Preview("Popover, not recording") { DayPreview(.gap, PreviewInstaller(health: .damaged)) }
  #Preview("Popover, activity missing") { DayPreview(.long, hasProblems: true) }
  #Preview("Popover, one session") { DayPreview(.gap, sessions: .one) }
  #Preview("Popover, three sessions") { DayPreview(.gap, sessions: .firstOfMany(3)) }
  #Preview("Popover, five sessions") { DayPreview(.gap, sessions: .firstOfMany(5)) }
  #Preview("Popover, many sessions") { DayPreview(.gap, sessions: .many) }
  #Preview("Popover, all done") { DayPreview(.gap, sessions: .done) }
  #Preview("Popover, listing the sessions of an import") {
    DayPreview(.gap, sessions: .firstOfMany(3), importing: .previewListing).preferredColorScheme(.dark)
  }
  #Preview("Popover, reading, dark") {
    DayPreview(.gap, sessions: .many, importing: .previewReading).preferredColorScheme(.dark)
  }
  #Preview("Popover, reading, light") {
    DayPreview(.gap, sessions: .many, importing: .previewReading).preferredColorScheme(.light)
  }
  #Preview("Popover, import finished") { DayPreview(.gap, sessions: .one, importing: .previewFinished) }
  #Preview("Popover, import failed") { DayPreview(.gap, importing: .previewFailed) }
  #Preview("Popover, checking") { PopoverPreview(model: .preview(PreviewInstaller(checks: false))) }
  #Preview("Popover, not installed") { PopoverPreview(model: .preview(PreviewInstaller(health: .notInstalled))) }
  #Preview("Popover, failed to load") {
    PopoverPreview(model: .preview(PreviewInstaller(health: .loadFailed(message: "no such export"))))
  }
  #Preview("Popover, no database") { PopoverPreview(model: .preview(failure: OpencodeError.timedOut)) }
  #Preview("Settings, recording") { SettingsPreview(model: .preview()) }
  #Preview("Settings, general") { SettingsPreview(model: .preview(login: .on, pane: .general)) }
  #Preview("Settings, approval needed") { SettingsPreview(model: .preview(login: .needsApproval, pane: .general)) }
  #Preview("Settings, no database") { SettingsPreview(model: .preview(failure: OpencodeError.timedOut)) }
#endif
