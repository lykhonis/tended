import Foundation
import Observation
import TrackerSetup

// Imported one by one: the type `Observation` of this module would hide the module of the same name from `@Observable`.
import struct TrackerCore.ActivityDay
import struct TrackerCore.AppPaths
import enum TrackerCore.ClockMinute
import struct TrackerCore.DayActivity
import struct TrackerCore.IngestHealth
import enum TrackerCore.ObservationKind
import struct TrackerCore.ObservationQuery
import protocol TrackerCore.ObservationStoring
import enum TrackerCore.OpencodeProcess
import enum TrackerCore.PluginHealth
import enum TrackerCore.RecordingHealth
import enum TrackerCore.RecordingState
import struct TrackerCore.SpoolStatus

/// Everything the health view shows, and what its buttons do.
@MainActor @Observable
final class HealthModel {
  enum Status: Equatable {
    case checking
    /// opencode could not be asked.
    case unknown
    case known(RecordingState)
  }

  /// An install that waits for the owner's word.
  struct Confirmation: Equatable {
    let action: PluginAction
    let plan: InstallPlan
  }

  enum ChangeOutcome {
    case done
    case refused
    case failed(any Error)
  }

  private struct Records {
    let ingest: IngestHealth
    let today: DayActivity
    let currentHalfHour: Int?
  }

  enum Removal {
    fileprivate static let kept = "What was recorded stays."
    static let title = "Remove plugin and skill"
    static let message = "opencode loses the plugin and the skill. Recording stops. \(kept)"
  }

  private(set) var confirmation: Confirmation?
  /// Whether the plugin is being installed or removed, or that is being prepared.
  private(set) var isChangingPlugin = false
  /// Whether this build may change the plugin at all.
  private let canChangePlugin: Bool

  private var foreignFolder: String?
  private var plugin: Result<PluginHealth, any Error>?
  private var spool: SpoolStatus?
  /// Whether a writer was alive when opencode was last asked, or since then.
  private var wroteSinceAsked = false
  /// The opencode that was there when it was last asked, and the one of the last look.
  private var askedOpencode = OpencodeProcess.none
  private var currentOpencode = OpencodeProcess.none
  /// Whether the folder of the plugin is by now in another state than the one that is shown.
  private var folderChanged = false
  private var records: Result<Records, any Error>?
  /// How many missing events the owner has already seen.
  private var reviewedLosses: Int
  private var failures: [Explanation] = []
  private var isStoring = true
  private var notice: Banner?
  private var runningCheck: Task<Void, Never>?
  private var automaticCheck: Task<Void, Never>?
  private var lastAutomaticCheckAt: Int64?
  /// Doubles while asking the same opencode does not help, since every check starts opencode's command several times.
  private var untilNextCheck = ClockMinute.milliseconds
  /// While opencode runs and could not be asked, the state is only a guess.
  private var longestWait: Int64 {
    if case .success(.notAsked) = plugin { 5 * ClockMinute.milliseconds } else { 60 * ClockMinute.milliseconds }
  }

  private let store: any ObservationStoring
  private let installer: any PluginInstalling
  private let spoolStatus: @Sendable () -> SpoolStatus
  private let opencodeProcess: @Sendable () async throws -> Int32?
  private let untilNextLook: @Sendable () async throws -> Void
  private let activity: RecordingActivity
  private let paths: AppPaths
  private let preferences: any Preferences
  private let now: @Sendable () -> Int64
  private let time: LocalTime
  private let reads = OneByOne()

  /// `follow` looks which process `opencodeProcess` gives each time `untilNextLook` returns.
  init(
    store: any ObservationStoring, installer: any PluginInstalling, spoolStatus: @escaping @Sendable () -> SpoolStatus,
    opencodeProcess: @escaping @Sendable () async throws -> Int32?,
    untilNextLook: @escaping @Sendable () async throws -> Void,
    activity: RecordingActivity, paths: AppPaths, preferences: any Preferences, canChangePlugin: Bool,
    now: @escaping @Sendable () -> Int64, time: LocalTime = LocalTime()
  ) {
    self.store = store
    self.installer = installer
    self.spoolStatus = spoolStatus
    self.opencodeProcess = opencodeProcess
    self.untilNextLook = untilNextLook
    self.activity = activity
    self.paths = paths
    self.canChangePlugin = canChangePlugin
    self.preferences = preferences
    self.now = now
    self.time = time
    reviewedLosses = preferences.string(for: .reviewedLosses).flatMap(Int.init) ?? 0
  }

  // MARK: What is shown

  var status: Status {
    switch (plugin, spool) {
    case (.failure, _): .unknown
    case (.success(let plugin), let spool?):
      .known(RecordingHealth.state(plugin: plugin, spool: spool, wroteSinceAsked: wroteSinceAsked))
    case (nil, _), (.success, nil): .checking
    }
  }

  /// `nil` until the state is known.
  var summary: RecordingSummary? {
    switch (status, plugin) {
    case (.known(let state), _): .of(state, paths: paths, foreignFolder: foreignFolder)
    case (.unknown, .failure(let error)):
      RecordingSummary(title: "Not checked", detail: .of(error), canCheckAgain: true)
    case (.unknown, _), (.checking, _): nil
    }
  }

  var isBusy: Bool { isChecking || isChangingPlugin }
  var isChecking: Bool { runningCheck != nil || automaticCheck != nil }
  var pluginAction: PluginAction? { summary?.action }
  var canRemovePlugin: Bool { summary?.canRemove ?? false }

  func canRemove(skill: SkillState?) -> Bool {
    switch skill {
    case .installed, .outdated, .damaged: canRemovePlugin || status == .known(.plugin(.notInstalled))
    case .notInstalled, .placeTaken, nil: canRemovePlugin
    }
  }

  /// Why this build may not make the change of the plugin that fits the state. `nil` when it may, or none does.
  var pluginChangeRefusal: String? {
    guard !canChangePlugin, pluginAction != nil || canRemovePlugin else { return nil }
    return Explanation.of(InstallError.outsideSandbox).text
  }
  var canCheckAgain: Bool { summary?.canCheckAgain ?? false }

  /// `nil` while it is not known.
  var lastActivity: String? {
    guard case .success(let records) = records else { return nil }
    return records.ingest.lastActivityAt.map { "Last activity \(time.dayAndTime($0))" } ?? "No activity yet"
  }

  /// `nil` when nothing is missing, as far as it is known.
  var missingEvents: MissingEvents? {
    guard case .success(let records) = records else { return nil }
    return MissingEvents(records.ingest)
  }

  var banners: [Banner] {
    var failures = failures
    if case .failure(let error) = records {
      failures.insert(.of(error, otherwise: "The records could not be read."), at: 0)
    }
    return [notice].compactMap(\.self) + failures.map { Banner(explanation: $0, isError: true) }
  }

  /// What the popover shows of all this: the state, the day, and the first thing that is wrong.
  var overview: Overview {
    guard let summary else { return .checking }
    let indicator = RecordingIndicator(status)
    let title = if case .known = status { indicator.label } else { summary.title }
    let detail = status == .known(.ready) ? summary.detail?.text : lastActivity
    return Overview(
      indicator: indicator, title: title, detail: detail, problem: problem(summary), ribbon: ribbon)
  }

  /// The menu bar has no room for words, so a failure to store shows there like any other reason not to record.
  var menuBarIndicator: RecordingIndicator { isStoring ? overview.indicator : .notRecording }

  private func problem(_ summary: RecordingSummary) -> Overview.Problem? {
    guard RecordingIndicator(status).isHealthy else {
      let text = status == .unknown ? summary.detail?.text : nil
      return Overview.Problem(
        text: text ?? summary.title, action: summary.action.map(Overview.Action.change) ?? .details,
        refusal: summary.action == nil ? nil : pluginChangeRefusal)
    }
    if let failure = banners.first(where: \.isError) {
      return Overview.Problem(text: failure.explanation.text, action: .details)
    }
    guard losses > reviewedLosses else { return nil }
    return Overview.Problem(text: "Some activity was not recorded", action: .review)
  }

  private var ribbon: Ribbon {
    guard case .success(let records) = records else { return .resting(time: time) }
    return Ribbon(records.today, current: records.currentHalfHour, time: time)
  }

  // MARK: Checking

  /// Asks opencode about the plugin and reads the rest again. A second call joins a check under way.
  func check() async {
    guard !isChangingPlugin else { return }
    let check = runningCheck ?? Task { await runCheck() }
    runningCheck = check
    await check.value
  }

  func follow(afterEachChange: () async -> Void = {}) async {
    async let _ = lookRegularly()
    for await _ in activity.changes {
      await refresh()
      await afterEachChange()
      checkAgain()
    }
    await automaticCheck?.value
  }

  /// Nothing is recorded when opencode starts and cannot load the plugin, or when the plugin is removed, so no change
  /// tells of it.
  private func lookRegularly() async {
    while (try? await untilNextLook()) != nil {
      await lookAtOpencode()
      await lookAtFolder()
      checkAgain()
    }
  }

  private func lookAtFolder() async {
    guard !isBusy else { return }
    let changed: Bool
    do {
      let problem = try await installer.folderProblem()
      guard case .success(let plugin) = plugin else { return }
      changed = problem != plugin.folderProblem
    } catch {
      // The check that follows shows why.
      changed = true
    }
    if changed, !folderChanged { untilNextCheck = ClockMinute.milliseconds }
    folderChanged = changed
  }

  @discardableResult
  private func lookAtOpencode() async -> OpencodeProcess {
    let found: OpencodeProcess
    do {
      found = try await opencodeProcess().map(OpencodeProcess.running) ?? .none
    } catch {
      // The check that follows shows why.
      found = .unknown
    }
    if found != currentOpencode { untilNextCheck = ClockMinute.milliseconds }
    currentOpencode = found
    return found
  }

  private func checkAgain() {
    guard needsCheck else {
      if plugin != nil { untilNextCheck = ClockMinute.milliseconds }
      return
    }
    guard !isBusy, !Task.isCancelled else { return }
    // The clock of the computer can also be set back.
    if let last = lastAutomaticCheckAt {
      let wait = min(untilNextCheck, longestWait)
      if abs(now() - last) < wait { return }
      untilNextCheck = min(wait * 2, longestWait)
    }
    automaticCheck = Task {
      await check()
      lastAutomaticCheckAt = now()
      automaticCheck = nil
    }
  }

  private var needsCheck: Bool {
    switch plugin {
    case .failure: true
    case .success(let plugin):
      folderChanged || RecordingHealth.asksAgain(plugin: plugin, asked: askedOpencode, current: currentOpencode)
    case nil: false
    }
  }

  private func runCheck() async {
    defer { runningCheck = nil }
    let asked = await lookAtOpencode()
    let found: Result<PluginHealth, any Error>
    do {
      let health = try await installer.check()
      foreignFolder = health == .foreignFolder ? try await installer.folder() : nil
      found = .success(health)
    } catch is CancellationError {
      return
    } catch {
      found = .failure(error)
    }
    // Before the plugin is shown, or a new plugin would for a moment stand beside the old state of the spool.
    await refresh()
    plugin = found
    askedOpencode = asked
    folderChanged = false
    wroteSinceAsked = isWriting
  }

  /// Reads what is recorded, without asking opencode.
  func refresh() async { await reads.run { await self.read() } }

  private func read() async {
    failures = activity.failures
    isStoring = activity.isStoring
    let day = ActivityDay(containing: now(), timeZone: time.timeZone)
    let currentHalfHour = day.halfHour(at: now())
    let read = await Blocking.run { [store, spoolStatus] in
      let records = Result {
        let minutes = try store.observations(
          ObservationQuery(range: day.range, kinds: [ObservationKind.inputMinute.rawValue]))
        return Records(
          ingest: try store.ingestHealth(), today: day.activity(inputMinutes: minutes.map(\.at)),
          currentHalfHour: currentHalfHour)
      }
      return (records: records, spool: spoolStatus())
    }
    records = read.records
    spool = read.spool
    if isWriting { wroteSinceAsked = true }
    // The count is smaller only when the database is a new one, and of that one nothing was reviewed yet.
    if case .success = read.records, losses < reviewedLosses { rememberReviewed(0) }
  }

  /// The owner looks at what is missing, so the popover no longer tells it.
  func review() async {
    await refresh()
    if losses > reviewedLosses { rememberReviewed(losses) }
  }

  private var isWriting: Bool { (spool?.liveServerWriters ?? 0) > 0 }

  private var losses: Int { missingEvents?.total ?? 0 }

  private func rememberReviewed(_ losses: Int) {
    reviewedLosses = losses
    preferences.store(String(losses), for: .reviewedLosses)
  }

  // MARK: Changing the plugin

  /// Shows what an install would create.
  func prepareInstall() async {
    guard let action = pluginAction else { return }
    await changePlugin { confirmation = Confirmation(action: action, plan: try await installer.plan()) }
  }

  /// An install under way can no longer be cancelled.
  func cancelInstall() {
    if !isChangingPlugin { confirmation = nil }
  }

  /// Installs exactly what is shown.
  func confirmInstall() async {
    guard let plan = confirmation?.plan, !isChangingPlugin else { return }
    await changePlugin(checksAnew: true) { try await installer.install(plan) }
    confirmation = nil
    await check()
  }

  @discardableResult
  func remove(skill: SkillState?, settle: () async -> Void = {}) async -> ChangeOutcome {
    guard canRemove(skill: skill) else { return .refused }
    let outcome = await changePlugin(
      checksAnew: true, otherwise: "The plugin or the skill could not be removed.", settle: settle
    ) {
      notice = Banner(explanation: Self.explanation(try await installer.remove()), isError: false, canDismiss: true)
    }
    if case .refused = outcome { return outcome }
    await check()
    return outcome
  }

  private static func explanation(_ result: RemovalResult) -> Explanation {
    let removed =
      switch (result.pluginRemoved, result.skillRemoved) {
      case (true, true): "Plugin and skill removed."
      case (true, false): "Plugin removed."
      case (false, true): "Skill removed."
      case (false, false): "There was nothing to remove."
      }
    let kept = result.projectLeftInOpencode == nil ? "" : " opencode may keep an empty project, which is harmless."
    return Explanation(text: "\(removed) \(Removal.kept)\(kept)")
  }

  func dismissNotice() { notice = nil }

  @discardableResult
  private func changePlugin(
    checksAnew: Bool = false, otherwise: String = "The plugin could not be changed.",
    settle: () async -> Void = {}, _ change: () async throws -> Void
  ) async -> ChangeOutcome {
    let outcome = await self.change(checksAnew: checksAnew, settle: settle, change)
    if case .failed(let error) = outcome {
      notice = Banner(explanation: .of(error, otherwise: otherwise), isError: true, canDismiss: true)
    }
    return outcome
  }

  func change(
    checksAnew: Bool, settle: () async -> Void = {}, _ change: () async throws -> Void
  ) async -> ChangeOutcome {
    guard canChangePlugin, !isChangingPlugin else { return .refused }
    isChangingPlugin = true
    notice = nil
    // A check can take 20 seconds, and the installer does one thing at a time.
    let cancelled = runningCheck
    cancelled?.cancel()
    await cancelled?.value
    let outcome = await Self.outcome(of: change)
    await settle()
    isChangingPlugin = false
    if checksAnew { plugin = nil }
    if checksAnew || cancelled != nil { runningCheck = Task { await runCheck() } }
    return outcome
  }

  private static func outcome(of change: () async throws -> Void) async -> ChangeOutcome {
    do {
      try await change()
      return .done
    } catch {
      return .failed(error)
    }
  }
}
