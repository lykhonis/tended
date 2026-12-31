import AppKit
import Synchronization
import TrackerCore
import TrackerReport
import TrackerSetup

@testable import TrackerApp

final class FakeSkills: SkillInstalling {
  enum Call: Equatable {
    case plan(String?)
    case state(String)
  }

  static let plan = InstallPlan(
    pluginFolder: FakeInstaller.samplePlan.pluginFolder, paths: FakeInstaller.samplePlan.paths,
    skill: InstallPlan.Skill(
      folder: "/config/skills/tended-dev",
      paths: ["/config/skills", "/config/skills/tended-dev", "/config/skills/tended-dev/SKILL.md"], body: "guide",
      isReplacement: false), replacesPlugin: false)

  let state = SharedValue<Result<SkillState, InstallError>>(.success(.notInstalled))
  let isHeld = SharedValue(false)
  let stateIsHeld = SharedValue(false)
  let planned = SharedValue<Result<InstallPlan, InstallError>>(.success(FakeSkills.plan))
  private let made = Mutex<[Call]>([])

  var calls: [Call] { made.withLock { $0 } }

  func plan(skillBody: String?) async throws -> InstallPlan {
    made.withLock { $0.append(.plan(skillBody)) }
    while isHeld.value { try await Task.sleep(for: .milliseconds(5)) }
    return try planned.value.get()
  }

  func skillState(body: String) async throws -> SkillState {
    made.withLock { $0.append(.state(body)) }
    while stateIsHeld.value { try await Task.sleep(for: .milliseconds(5)) }
    return try state.value.get()
  }
}

final class FakeImports: ImportStoring {
  let records = SharedValue<Result<[ImportRecord], SampleError>>(.success([]))

  let reads = SharedValue(0)
  let firstReadIsHeld = SharedValue(false)
  let secondReadIsHeld = SharedValue(false)

  func recordImport(range: TimeRange, sessionIDs: Set<String>, at: Int64) throws {}
  func imports() throws -> [ImportRecord] {
    let found = try records.value.get()
    reads.update { $0 += 1 }
    if reads.value == 1 { hold { firstReadIsHeld.value } }
    if reads.value == 2 { hold { secondReadIsHeld.value } }
    return found
  }
}

final class Seconds: Sendable {
  let started = SharedValue(0)
  let over = SharedValue<Set<Int>>([])

  func next() async throws {
    let own = started.count()
    while !over.value.contains(own) { try await Task.sleep(for: .milliseconds(2)) }
  }
}

extension SharedValue<Int> {
  fileprivate func count() -> Int {
    var own = 0
    update {
      $0 += 1
      own = $0
    }
    return own
  }
}

@MainActor struct MaintenanceBench {
  nonisolated static let lateOn15January2026: Int64 = 1_768_521_000_000

  let health: HealthBench
  let skills = FakeSkills()
  let importer = FakeHistoryImporter()
  let imports = FakeImports()
  let ends: ImportEnds
  let announced = SharedValue<[String]>([])
  let seconds = Seconds()
  let givesUp = SharedValue(false)
  let services: AppServices
  let skill: SkillModel
  let history: HistoryImportModel

  init(
    plugin: PluginHealth = .installed, skill state: SkillState = .notInstalled, canChangePlugin: Bool = true,
    importer other: (any HistoryImporting)? = nil
  ) {
    health = HealthBench(state: plugin)
    skills.state.value = .success(state)
    let records = PreviewRecords()
    services = AppServices(
      store: health.store, installer: health.installer, spoolStatus: { [spool = health.spool] in spool.value },
      opencodeProcess: { 100 }, activity: health.activity, readSpool: {}, watchPresence: {},
      config: FakeConfigService(), calculation: records, corrections: records, imports: imports, snapshots: records,
      importer: other ?? importer, reports: ReportService(calculation: records, snapshots: records), skills: skills,
      configPaths: AppServices.samplePaths, productName: "Tended Dev")
    ends = ImportEnds { [announced] text in announced.update { $0.append(text) } }
    skill = SkillModel(services: services, health: health.model, canChangePlugin: canChangePlugin)
    history = HistoryImportModel(
      services: services, now: RunningApp(services: services, now: { Self.lateOn15January2026 }).now,
      time: LocalTime(locale: Locale(identifier: "en_GB"), timeZone: .gmt), ends: ends,
      untilGivingUp: { [givesUp] in while !givesUp.value { try await Task.sleep(for: .milliseconds(5)) } },
      untilSeen: { [seconds] in try await seconds.next() })
  }

  func app() -> AppModel {
    AppModel(
      name: "Tended Dev", paths: AppPaths(bundleName: "Tended Dev", homeDirectory: "/Users/sample"),
      build: BuildMode(isDebug: true, isInSandbox: true),
      login: LoginItemModel(service: NoLogin(), isAvailable: false), preferences: MemoryPreferences(),
      menuBar: MenuBarFakes(reducesMotion: true).parts, wakes: AsyncStream { _ in }, now: { Self.lateOn15January2026 },
      open: { [services] in services })
  }

  func whileSeen(_ steps: () async -> Void) async {
    let following = Task { [history] in await history.follow() }
    await until { history.canImport || history.running != nil }
    await steps()
    givesUp.value = true
    following.cancel()
    await following.value
  }
}

private struct NoLogin: LoginItemService {
  func status() -> LoginItemStatus { .off }
  func register() throws {}
  func unregister() throws {}
  func openSettings() {}
}

final class KeyWindow: NSWindow {
  override var isKeyWindow: Bool { true }

  init(_ content: NSViewController, size: CGSize = .zero) {
    super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true)
    isReleasedWhenClosed = false
    contentViewController = content
    if size != .zero { setContentSize(size) }
    layoutIfNeeded()
  }

  func descendants<View: NSView>(_ type: View.Type) -> [View] {
    func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
    return contentView.map(all)?.compactMap { $0 as? View } ?? []
  }
}

func shownShare(in window: KeyWindow) -> Double? {
  window.descendants(NSProgressIndicator.self).first { !$0.isIndeterminate }.map { $0.doubleValue / $0.maxValue }
}
