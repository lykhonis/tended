import AppKit
import Observation
import TrackerConfig

// Imported one by one: the type `Observation` of this module would hide the module of the same name from `@Observable`.
import struct TrackerCore.AppPaths
import protocol TrackerCore.CalculationLoading
import enum TrackerCore.Config
import struct TrackerCore.ConfigPaths
import protocol TrackerCore.CorrectionStoring
import protocol TrackerCore.ImportStoring
import protocol TrackerCore.ObservationStoring
import protocol TrackerCore.SnapshotStoring
import struct TrackerCore.SpoolStatus
import struct TrackerReport.ReportService

public struct AppServices: Sendable {
  let store: any ObservationStoring
  let installer: any PluginInstalling
  let spoolStatus: @Sendable () -> SpoolStatus
  let opencodeProcess: @Sendable () async throws -> Int32?
  let activity: RecordingActivity
  let readSpool: @Sendable () async throws -> Void
  let watchPresence: @Sendable () async throws -> Void
  let config: any ConfigServing
  let calculation: any CalculationLoading
  let corrections: any CorrectionStoring
  let imports: any ImportStoring
  let snapshots: any SnapshotStoring
  let importer: any HistoryImporting
  let reports: ReportService
  let skills: any SkillInstalling
  let skillBody: String
  let configFile: String

  // `opencodeProcess` is asked twice a minute, so it must cost little.
  public init(
    store: any ObservationStoring, installer: any PluginInstalling, spoolStatus: @escaping @Sendable () -> SpoolStatus,
    opencodeProcess: @escaping @Sendable () async throws -> Int32?, activity: RecordingActivity,
    readSpool: @escaping @Sendable () async throws -> Void,
    watchPresence: @escaping @Sendable () async throws -> Void, config: any ConfigServing,
    calculation: any CalculationLoading, corrections: any CorrectionStoring, imports: any ImportStoring,
    snapshots: any SnapshotStoring, importer: any HistoryImporting, reports: ReportService,
    skills: any SkillInstalling, configPaths: ConfigPaths, productName: String
  ) {
    self.store = store
    self.installer = installer
    self.spoolStatus = spoolStatus
    self.opencodeProcess = opencodeProcess
    self.activity = activity
    self.readSpool = readSpool
    self.watchPresence = watchPresence
    self.config = config
    self.calculation = calculation
    self.corrections = corrections
    self.imports = imports
    self.snapshots = snapshots
    self.importer = importer
    self.reports = reports
    self.skills = skills
    skillBody = Config.guide(paths: configPaths, productName: productName)
    configFile = configPaths.config
  }
}

/// The app from its start to its end.
@MainActor @Observable
public final class AppModel {
  enum Phase {
    case starting
    case running(HealthModel)
    case failed(RecordingSummary)
  }

  private(set) var phase = Phase.starting
  private(set) var running: RunningApp?
  private(set) var sessions: SessionsModel?
  private(set) var importLine: ImportLineModel?
  private(set) var skill: SkillModel?
  private(set) var history: HistoryImportModel?
  private(set) var configNotice: NoticeModel?
  let name: String
  let login: LoginItemModel
  let settings: SettingsModel
  public let appearance: AppearanceModel
  let menuBar: MenuBarSettings
  let build: BuildMode

  private let paths: AppPaths
  private let preferences: any Preferences
  private let menuBarParts: MenuBarParts
  private let wakes: AsyncStream<Void>
  private let now: @Sendable () -> Int64
  private let open: @Sendable () throws -> AppServices
  private var opening: Task<Void, Never>?
  private var following: Task<Void, Never>?
  private var moving: Task<Void, Never>?
  private var recording: [Task<Void, Never>] = []
  private var configuring: [Task<Void, Never>] = []
  private var isPopoverOpen = false

  public convenience init(
    name: String, paths: AppPaths, build: BuildMode, login: LoginItemModel, wakes: AsyncStream<Void>,
    now: @escaping @Sendable () -> Int64, open: @escaping @Sendable () throws -> AppServices
  ) {
    self.init(
      name: name, paths: paths, build: build, login: login, preferences: build.preferences, menuBar: .system,
      wakes: wakes, now: now, open: open)
  }

  init(
    name: String, paths: AppPaths, build: BuildMode, login: LoginItemModel, preferences: any Preferences,
    menuBar parts: MenuBarParts, wakes: AsyncStream<Void>, now: @escaping @Sendable () -> Int64,
    open: @escaping @Sendable () throws -> AppServices
  ) {
    self.name = name
    self.paths = paths
    self.build = build
    self.login = login
    self.preferences = preferences
    settings = SettingsModel(preferences: preferences)
    menuBarParts = parts
    self.wakes = wakes
    self.now = now
    self.open = open
    menuBar = MenuBarSettings(preferences: preferences, reduceMotion: parts.reduceMotion)
    appearance = AppearanceModel(preferences: preferences) { NSApplication.shared.appearance = $0 }
  }

  var overview: Overview {
    switch phase {
    case .starting: .checking
    case .running(let health): health.overview
    case .failed(let summary):
      Overview(
        indicator: .notRecording, title: RecordingIndicator.notRecording.label,
        problem: Overview.Problem(text: summary.title, action: .details), ribbon: .resting())
    }
  }

  /// What the menu bar item shows.
  var menuBarIndicator: RecordingIndicator { health?.menuBarIndicator ?? overview.indicator }

  var motionFacts: MenuBarMotion.Facts {
    MenuBarMotion.Facts(
      indicator: menuBarIndicator, agentWorks: sessions?.agentWorks ?? false, animates: menuBar.animates,
      reducesMotion: menuBar.reducesMotion, isPopoverOpen: isPopoverOpen,
      showsDot: configNotice?.showsDot ?? false)
  }

  func popoverOpened() async {
    guard !isPopoverOpen else { return }
    isPopoverOpen = true
    configNotice?.popoverOpened()
    sessions?.popoverOpened()
    // The check takes longer, so what is recorded shows before it.
    await refresh()
    await health?.check()
  }

  func popoverClosed() {
    isPopoverOpen = false
    configNotice?.popoverClosed()
  }

  func refresh() async {
    async let health: Void? = health?.refresh()
    async let sessions: Void = refreshSessions()
    _ = await (health, sessions)
  }

  private func refreshSessions() async { await sessions?.refresh { self.isPopoverOpen } }

  /// The part of the solution that comes after the Recording pane is open.
  func solve(_ action: Overview.Action) async {
    switch action {
    case .change: await health?.prepareInstall()
    case .review: await health?.review()
    case .details: break
    }
  }

  /// The Recording pane appeared, or its window came to the front. macOS tells this also to a pane behind the one that is
  /// shown, whose content the owner does not see.
  func recordingPaneSeen() async {
    guard settings.pane == .recording else { return }
    await health?.review()
    await health?.check()
  }

  private var health: HealthModel? {
    if case .running(let health) = phase { health } else { nil }
  }

  /// Returns when the app records, or cannot.
  public func start() async {
    let opening = Task { await openServices() }
    self.opening = opening
    await opening.value
  }

  public func stop() async {
    await opening?.value
    following?.cancel()
    moving?.cancel()
    await moving?.value
    for part in configuring + recording { part.cancel() }
    await running?.services.importer.stop()
    for part in recording { await part.value }
  }

  private func openServices() async {
    let services: AppServices
    do {
      services = try await Blocking.run(open)
    } catch {
      phase = .failed(.ofOpening(error))
      return
    }
    let health = HealthModel(
      store: services.store, installer: services.installer, spoolStatus: services.spoolStatus,
      opencodeProcess: services.opencodeProcess, untilNextLook: { try await Task.sleep(for: .seconds(30)) },
      activity: services.activity, paths: paths, preferences: preferences,
      canChangePlugin: build.canChangePlugin, now: now)
    let sessions = SessionsModel(store: services.store, activity: services.activity, now: now)
    self.sessions = sessions
    let follower = MenuBarFollower(
      ticker: menuBarParts.ticker, facts: { [weak self] in self?.motionFacts ?? .atRest },
      readSessions: { [weak sessions] in await sessions?.refresh() }, wait: menuBarParts.wait)
    recording = [
      Self.run(services.readSpool, .reader, services.activity),
      Self.run(services.watchPresence, .monitor, services.activity),
    ]
    following = Task {
      await health.follow {
        await refreshSessions()
        follower.stored()
      }
    }
    moving = Task { await follower.follow() }
    let running = RunningApp(services: services, now: now)
    self.running = running
    importLine = ImportLineModel(importer: services.importer, ends: running.importEnds)
    skill = SkillModel(services: services, health: health, canChangePlugin: build.canChangePlugin)
    history = HistoryImportModel(services: services, now: running.now, ends: running.importEnds)
    let configNotice = NoticeModel(
      config: services.config, mark: running.notice, start: running.configStart, time: LocalTime(),
      isPopoverOpen: isPopoverOpen, showFile: { ExplanationView.show(path: services.configFile) })
    self.configNotice = configNotice
    phase = .running(health)
    Task { await health.check() }
    Task { await refreshSessions() }
    await configure(running, telling: configNotice)
  }

  private func configure(_ running: RunningApp, telling configNotice: NoticeModel) async {
    let updates = await running.services.config.updates
    configuring = [
      Task {
        for await overview in updates where !Task.isCancelled {
          running.notice.noticed(version: overview.notice?.version)
          configNotice.took(overview)
        }
      },
      Task { [wakes] in
        await running.configStart.start()
        for await _ in wakes { await Self.reload(running) }
      },
    ]
  }

  private static func reload(_ running: RunningApp) async {
    guard running.configStart.failure == nil else { return await running.configStart.start() }
    try? await ReportedConfig(service: running.services.config).look()
  }

  private static func run(
    _ part: @escaping @Sendable () async throws -> Void, _ source: RecordingActivity.Source,
    _ activity: RecordingActivity
  ) -> Task<Void, Never> {
    Task {
      do {
        try await part()
        if !Task.isCancelled { activity.ended(source) }
      } catch {
        activity.failed(error, source)
      }
    }
  }
}
