#if DEBUG
  import SwiftUI
  import TrackerCore
  import TrackerSetup

  /// Invented data for the previews. Installing and removing change what the next check gives.
  actor PreviewInstaller: PluginInstalling {
    private var health: PluginHealth
    private let error: InstallError?
    private let checks: Bool

    init(health: PluginHealth = .installed, error: InstallError? = nil, checks: Bool = true) {
      self.health = health
      self.error = error
      self.checks = checks
    }

    func check() async throws -> PluginHealth {
      if !checks { try await Task.sleep(for: .seconds(3600)) }
      return health
    }

    func folderProblem() async throws -> PluginHealth? { health.folderProblem }

    func folder() async throws -> String { "/Users/sample/.config/opencode/plugins/tended" }

    func plan() async throws -> InstallPlan {
      let folder = "/Users/sample/.config/opencode/plugins"
      let files = ["", "/install.json", "/package.json", "/src", "/src/index.ts", "/src/install.ts", "/src/spool.ts"]
      return InstallPlan(
        pluginFolder: "\(folder)/tended", paths: [folder] + files.map { "\(folder)/tended\($0)" },
        replacesPlugin: health != .notInstalled)
    }

    func install(_ plan: InstallPlan) async throws {
      if let error { throw error }
      health = .installed
    }

    func remove() async throws -> RemovalResult {
      health = .notInstalled
      return RemovalResult(projectLeftInOpencode: "/Users/sample/check", pluginRemoved: true, skillRemoved: false)
    }
  }

  /// Invented days, as the hours with input and how many of ten minutes have some.
  enum PreviewDay: CaseIterable {
    case empty, firstMinutes, gap, long

    /// The time of the day it is seen at, as an hour.
    var now: Double {
      switch self {
      case .empty: 8.2
      case .firstMinutes: 9.15
      case .gap: 17.4
      case .long: 23.3
      }
    }

    private var parts: [(from: Double, to: Double, ofTen: Int)] {
      switch self {
      case .empty: []
      case .firstMinutes: [(9, 9.15, 9)]
      case .gap:
        [
          (8.5, 9, 2), (9, 9.5, 5), (9.5, 10, 8), (10, 11, 10), (11, 11.5, 6), (11.5, 12, 3), (14.5, 15, 2),
          (15, 15.5, 6), (15.5, 16.5, 9), (16.5, 17, 7), (17, 17.4, 10),
        ]
      case .long:
        [
          (6.5, 7, 1), (7, 7.5, 4), (7.5, 8.5, 7), (8.5, 10, 10), (10, 10.5, 5), (10.5, 12, 9), (12, 12.5, 4),
          (12.5, 13, 1), (13, 13.5, 3), (13.5, 14.5, 7), (14.5, 16.5, 10), (16.5, 17, 6), (17, 18, 8), (18, 18.5, 3),
          (20, 20.5, 2), (20.5, 21.5, 5), (21.5, 22.5, 9), (22.5, 23.3, 6),
        ]
      }
    }

    static func time(_ hour: Double) -> Int64 {
      Int64((Calendar.current.startOfDay(for: .now).timeIntervalSince1970 + hour * 3600) / 60)
        * ClockMinute.milliseconds
    }

    var inputMinutes: [Int64] {
      parts.flatMap { part in
        stride(from: Self.time(part.from), to: Self.time(part.to), by: Int(ClockMinute.milliseconds))
          // Scattered, and the same each time.
          .filter { Int($0 / ClockMinute.milliseconds * 7 % 10) < part.ofTen }
      }
    }
  }

  struct PreviewStore: ObservationStoring {
    var hasProblems = false
    var day = PreviewDay.gap
    var sessions: [Observation] = []

    func ingestHealth() throws -> IngestHealth {
      IngestHealth(
        issues: hasProblems ? [.damaged: 2, .unknownKind: 1204] : [:],
        droppedLines: hasProblems ? [.writeFailed: 31] : [:], lastActivityAt: day.inputMinutes.last)
    }

    func store(_ batch: SpoolBatch) throws -> Int { 0 }
    func insert(_ observations: [Observation], receivedAt: Int64) throws -> Int { 0 }
    func observations(_ query: ObservationQuery) throws -> [Observation] {
      let input = day.inputMinutes.map {
        Observation(id: "input-\($0)", source: .presence, at: $0, sessionID: nil, data: .inputMinute(lastInputAt: $0))
      }
      return (input + sessions).filter { query.kinds?.contains($0.kind) ?? true }
    }

    func spoolPosition(file: String) throws -> Int64? { nil }
    func spoolFiles() throws -> Set<String> { [] }
    func forgetSpoolFile(_ file: String) throws {}
  }

  extension HealthModel {
    static func preview(
      _ installer: PreviewInstaller, store: PreviewStore = PreviewStore(),
      spool: SpoolStatus = SpoolStatus(folder: .ok, liveServerWriters: 1), failure: (any Error)? = nil
    ) -> HealthModel {
      let activity = RecordingActivity()
      if let failure { activity.failed(failure, .presence(.storage)) }
      return HealthModel(
        store: store, installer: installer, spoolStatus: { spool }, opencodeProcess: { 1 },
        untilNextLook: { try await Task.sleep(for: .seconds(3600)) }, activity: activity,
        paths: AppPaths(bundleName: "Tended", homeDirectory: "/Users/sample"),
        preferences: MemoryPreferences(), canChangePlugin: true, now: { PreviewDay.time(store.day.now) })
    }
  }

  private struct HealthPreview: View {
    let model: HealthModel
    var prepare: (HealthModel) async -> Void = { _ in }

    var body: some View {
      Form { HealthView(model: model, look: {}, remove: { await model.remove(skill: nil) }) }
        .formStyle(.grouped)
        .frame(width: Look.Settings.width, height: Look.Settings.height)
        .task {
          await model.check()
          await prepare(model)
        }
    }
  }

  #Preview("Recording") { HealthPreview(model: .preview(PreviewInstaller())) }
  #Preview("Checking") { HealthPreview(model: .preview(PreviewInstaller(checks: false))) }
  #Preview("Not installed") { HealthPreview(model: .preview(PreviewInstaller(health: .notInstalled))) }
  #Preview("Confirmation") {
    HealthPreview(model: .preview(PreviewInstaller(health: .notInstalled))) { await $0.prepareInstall() }
  }
  #Preview("Install failed") {
    HealthPreview(model: .preview(PreviewInstaller(health: .notInstalled, error: .busy))) {
      await $0.prepareInstall()
      await $0.confirmInstall()
    }
  }
  #Preview("Removed") {
    HealthPreview(model: .preview(PreviewInstaller())) { await $0.remove(skill: nil) }
  }
  #Preview("Damaged") { HealthPreview(model: .preview(PreviewInstaller(health: .damaged))) }
  #Preview("Outdated") { HealthPreview(model: .preview(PreviewInstaller(health: .outdated))) }
  #Preview("Folder name taken") { HealthPreview(model: .preview(PreviewInstaller(health: .foreignFolder))) }
  #Preview("Not loaded") { HealthPreview(model: .preview(PreviewInstaller(health: .notLoaded))) }
  #Preview("Failed to load") {
    HealthPreview(
      model: .preview(
        PreviewInstaller(health: .loadFailed(message: "SyntaxError: Unexpected end of file in src/index.ts")))
    )
  }
  #Preview("Ready") {
    HealthPreview(
      model: .preview(PreviewInstaller(health: .notAsked), spool: SpoolStatus(folder: .ok, liveServerWriters: 0)))
  }
  #Preview("Not writing") {
    HealthPreview(model: .preview(PreviewInstaller(), spool: SpoolStatus(folder: .ok, liveServerWriters: 0)))
  }
  #Preview("Storage missing") {
    HealthPreview(model: .preview(PreviewInstaller(), spool: SpoolStatus(folder: .missing, liveServerWriters: 0)))
  }
  #Preview("Storage not writable") {
    HealthPreview(model: .preview(PreviewInstaller(), spool: SpoolStatus(folder: .notWritable, liveServerWriters: 0)))
  }
  #Preview("Missing events and a failure") {
    HealthPreview(
      model: .preview(PreviewInstaller(), store: PreviewStore(hasProblems: true), failure: OpencodeError.timedOut))
  }
#endif
