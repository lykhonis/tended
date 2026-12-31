#if DEBUG
  import SwiftUI
  import TrackerCollect
  import TrackerCore
  import TrackerReport
  import TrackerSetup

  private struct PaneSkills: SkillInstalling {
    let state: SkillState
    let plugin: PluginHealth

    func plan(skillBody: String?) async throws -> InstallPlan {
      let plugin = try await PreviewInstaller(health: plugin).plan()
      let folder = "/Users/sample/.config/opencode/skills"
      let skill = InstallPlan.Skill(
        folder: "\(folder)/tended", paths: [folder, "\(folder)/tended", "\(folder)/tended/SKILL.md"], body: "",
        isReplacement: state != .notInstalled)
      return InstallPlan(
        pluginFolder: plugin.pluginFolder, paths: plugin.paths, skill: skill, replacesPlugin: plugin.replacesPlugin)
    }

    func skillState(body: String) async throws -> SkillState { state }
  }

  private struct PaneImports: ImportStoring {
    let records: [ImportRecord]

    func recordImport(range: TimeRange, sessionIDs: Set<String>, at: Int64) throws {}
    func imports() throws -> [ImportRecord] { records }
  }

  private struct PaneImporter: HistoryImporting {
    let progress: ImportProgress?

    var updates: AsyncStream<ImportProgress?> { AsyncStream { $0.yield(progress) } }
    func start(range: TimeRange) async -> Bool { false }
    func stop() async {}
  }

  struct MaintenancePreview: View {
    enum Sample { case idle, listing, reading, finished, failed }

    let health: HealthModel
    let skill: SkillModel
    let history: HistoryImportModel
    var prepare: (Self) async -> Void = { _ in }

    init(
      plugin: PluginHealth = .installed, skill state: SkillState = .installed, _ sample: Sample = .idle,
      prepare: @escaping (Self) async -> Void = { _ in }
    ) {
      let records = PreviewRecords()
      let installer = PreviewInstaller(health: plugin)
      health = .preview(installer)
      self.prepare = prepare
      let services = AppServices(
        store: PreviewStore(), installer: installer,
        spoolStatus: { SpoolStatus(folder: .ok, liveServerWriters: 1) }, opencodeProcess: { 1 },
        activity: RecordingActivity(), readSpool: {}, watchPresence: {}, config: PreviewConfig(),
        calculation: records, corrections: records, imports: PaneImports(records: Self.records(sample)),
        snapshots: records, importer: PaneImporter(progress: Self.progress(sample)),
        reports: ReportService(calculation: records, snapshots: records),
        skills: PaneSkills(state: state, plugin: plugin),
        configPaths: ConfigPaths(config: "", schema: "", status: "", guide: ""), productName: "Tended")
      skill = SkillModel(services: services, health: health, canChangePlugin: true)
      history = HistoryImportModel(services: services, now: Self.now, ends: ImportEnds())
    }

    var body: some View {
      ScrollViewReader { scroll in
        Form {
          HealthView(model: health, skill: skill.state, remove: skill.remove)
          SkillSection(model: skill)
          HistoryImportSection(model: history, scroll: scroll)
        }
        .formStyle(.grouped)
      }
      .frame(width: Look.Settings.width, height: Look.Settings.height)
      .task { await history.follow() }
      .task {
        await health.check()
        await history.look()
        await skill.look()
        await prepare(self)
      }
    }

    private static let now: @Sendable () -> Int64 = { PreviewDay.time(PreviewStore().day.now) }
    private static let range = ImportDays(upTo: now(), in: .current).range

    private static func records(_ sample: Sample) -> [ImportRecord] {
      sample == .finished ? [ImportRecord(range: range, sessionIDs: Set((1...1237).map(String.init)))] : []
    }

    private static func progress(_ sample: Sample) -> ImportProgress? {
      func progress(_ phase: ImportPhase, total: Int? = nil, secondsLeft: Int? = nil) -> ImportProgress {
        ImportProgress(
          range: range, phase: phase, sessionsDone: total == nil ? 0 : 312, sessionsTotal: total, sessionsSkipped: 0,
          recent: [], secondsLeft: secondsLeft)
      }
      return switch sample {
      case .idle: nil
      case .listing: progress(.listing)
      case .reading: progress(.reading, total: 1240, secondsLeft: 180)
      case .finished:
        progress(
          .finished(
            ImportSummary(
              range: range, sessionsStored: 1237, observationsStored: 9000,
              skipped: [.commandFailed: 2, .unexpectedOutput: 1]), at: range.end))
      case .failed: progress(.failed(.opencodeFailed, at: range.end))
      }
    }
  }

  #Preview("Skill installed, dark") { MaintenancePreview().preferredColorScheme(.dark) }
  #Preview("Skill installed, light") { MaintenancePreview().preferredColorScheme(.light) }
  #Preview("Skill not installed") { MaintenancePreview(plugin: .notInstalled, skill: .notInstalled) }
  #Preview("Only the skill installed") { MaintenancePreview(plugin: .notInstalled) }
  #Preview("Skill damaged") { MaintenancePreview(skill: .damaged) }
  #Preview("Place taken") {
    MaintenancePreview(skill: .placeTaken(path: "/Users/sample/.config/opencode/skills/tended"))
  }
  #Preview("Skill confirmation, dark") {
    MaintenancePreview(skill: .notInstalled) { await $0.skill.prepareInstall() }.preferredColorScheme(.dark)
  }
  #Preview("Skill confirmation, light") {
    MaintenancePreview(skill: .notInstalled) { await $0.skill.prepareInstall() }.preferredColorScheme(.light)
  }
  #Preview("Days of an import, dark") { MaintenancePreview { $0.history.askForDays() }.preferredColorScheme(.dark) }
  #Preview("Days of an import, light") { MaintenancePreview { $0.history.askForDays() }.preferredColorScheme(.light) }
  #Preview("Listing") { MaintenancePreview(.listing) }
  #Preview("Import runs") { MaintenancePreview(.reading) }
  #Preview("Import finished") { MaintenancePreview(.finished) }
  #Preview("Import failed") { MaintenancePreview(.failed) }
#endif
