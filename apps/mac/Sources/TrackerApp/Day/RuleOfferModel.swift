import Observation

import enum TrackerConfig.SubmitResult
// One by one: the type `Observation` would hide the module `@Observable` needs.
import struct TrackerCore.CalculationInput
import protocol TrackerCore.CalculationLoading
import struct TrackerCore.ConfigVersion
import enum TrackerCore.Facts
import enum TrackerCore.FolderRuleObstacle
import typealias TrackerCore.LocalDay
import struct TrackerCore.SessionInfo
import protocol TrackerCore.SnapshotStoring
import struct TrackerCore.ZoneHistory

@MainActor @Observable
final class RuleOfferModel {
  struct Rule: Equatable, Sendable {
    let folder: String
    let target: AssignTarget
  }

  enum Preview: Equatable {
    case loading, failed
    case ready(AssignEffect.Effect)
  }

  private struct Basis: Equatable {
    var inForce: ConfigVersion?
    var today: LocalDay
  }

  private(set) var rule: Rule?
  private(set) var day: LocalDay = ""
  private(set) var preview = Preview.loading
  private(set) var replacesLayout = false
  private(set) var isSaving = false
  private(set) var failure: Explanation?
  private(set) var withdrawn: Explanation?

  private var latest = Basis(today: "")
  @ObservationIgnored private var zones = ZoneHistory(changes: [])
  @ObservationIgnored private var shown: RulePreview?
  @ObservationIgnored private var loading: Task<Void, Never>?
  @ObservationIgnored private var loadedFor: Basis?

  private let calculation: any CalculationLoading
  private let snapshots: any SnapshotStoring
  private let config: any ConfigServing
  private let now: @Sendable () -> Int64

  init(
    calculation: any CalculationLoading, snapshots: any SnapshotStoring, config: any ConfigServing,
    now: @escaping @Sendable () -> Int64
  ) {
    self.calculation = calculation
    self.snapshots = snapshots
    self.config = config
    self.now = now
  }

  var today: LocalDay { latest.today }
  var isEmpty: Bool { rule == nil && withdrawn == nil }

  func offer(for session: SessionInfo?, to target: AssignTarget, in input: CalculationInput) {
    guard !isSaving else { return }
    clear()
    zones = Facts.zones(observations: input.observations)
    latest = Basis(inForce: input.config.inForce, today: zones.day(at: now()))
    guard let folder = session?.folders.last?.directory else { return }
    let rule = Rule(folder: folder, target: target)
    guard input.config.obstacle(to: rule, on: today) == nil else { return }
    (self.rule, day) = (rule, today)
    loadAnew()
  }

  func choose(_ day: LocalDay) {
    guard rule != nil, !isSaving, day != self.day, day <= today else { return }
    self.day = day
    failure = nil
    loadAnew()
  }

  func tryAgain() {
    guard preview == .failed else { return }
    failure = nil
    loadAnew()
  }

  func follow(_ inForce: ConfigVersion?) {
    latest.inForce = inForce
    renewToday()
  }

  func renewToday() {
    latest.today = zones.day(at: now())
    loadWhatChanged()
  }

  func save() async {
    guard rule != nil, !isSaving, case .ready = preview, let shown else { return }
    stopLoading()
    (isSaving, failure) = (true, nil)
    let result = await submit(shown)
    isSaving = false
    switch result {
    case .success(let answer):
      failure = Self.refusal(of: answer)
      if failure == nil { clear() } else if answer == .notLatest { loadAnew() } else { loadWhatChanged() }
    case .failure(let error):
      failure = .of(error, otherwise: "The rule could not be saved.")
      loadWhatChanged()
    }
  }

  func dismiss() { if !isSaving { clear() } }

  static func refusal(of result: SubmitResult) -> Explanation? {
    switch result {
    case .accepted: nil
    case .notLatest: Explanation(text: "The configuration changed after this was shown. Nothing was saved.")
    case .invalid(let issues):
      Explanation(text: "The configuration does not allow this rule.", technical: issues.first?.detail)
    case .textWouldLoseValues:
      Explanation(text: "The file could not hold every value of the configuration. Nothing was saved.")
    case .fileChanged: Explanation(text: "The configuration file was just edited. Nothing was saved. Try again.")
    case .fileInvalid: Explanation(text: "The configuration file has an error. Correct it, then try again.")
    case .fileConflict:
      Explanation(text: "The configuration file and the app differ. Settle that first, then try again.")
    case .noSuchDay: Explanation(text: "This day is not in the calendar.")
    }
  }

  static func reason(of obstacle: FolderRuleObstacle) -> Explanation {
    switch obstacle {
    case .noSuchTarget: Explanation(text: "The client or project is not active any more. No rule was added.")
    case .shared: Explanation(text: "Clients share this folder now. No rule was added.")
    case .ignored: Explanation(text: "This folder is ignored now. No rule was added.")
    case .hasRule: Explanation(text: "This folder has a rule now. No other was added.")
    case .decidesTheSame: Explanation(text: "The rule of a folder above does the same now. No other was added.")
    }
  }

  private func submit(_ shown: RulePreview) async -> Result<SubmitResult, any Error> {
    do {
      return .success(try await config.submit(shown.document, appliesFrom: day, versionInForce: shown.inForce?.version))
    } catch {
      return .failure(error)
    }
  }

  private func clear() {
    stopLoading()
    (rule, withdrawn, failure, shown, loadedFor, preview) = (nil, nil, nil, nil, nil, .loading)
  }

  private func stopLoading() {
    loading?.cancel()
    loading = nil
  }

  private func loadAnew() {
    stopLoading()
    (preview, shown) = (.loading, nil)
    load()
  }

  // The load under way is not cancelled, or changes in quick succession would let none end.
  private func loadWhatChanged() {
    if !isSaving, loading == nil, latest != loadedFor { load() }
  }

  private func load() {
    guard let rule else { return }
    let moment = now()
    latest.today = zones.day(at: moment)
    let asked = latest
    loading = Task { [day, zones, calculation, snapshots, config] in
      do {
        let loaded = try await RulePreview.load(
          rule, from: day, until: asked.today, zones: zones, now: moment, calculation: calculation, snapshots: snapshots
        )
        let replacesLayout = await config.overview.fileDiffersFromAppLayout
        guard !Task.isCancelled else { return }
        self.replacesLayout = replacesLayout
        take(loaded, askedFor: asked)
      } catch {
        guard !Task.isCancelled else { return }
        (preview, shown, loadedFor) = (.failed, nil, asked)
        failure = .of(error, otherwise: "The effect of the rule could not be calculated.")
      }
      loading = nil
      loadWhatChanged()
    }
  }

  private func take(_ loaded: RulePreview.Loaded, askedFor asked: Basis) {
    switch loaded {
    case .preview(let loaded):
      let found = Basis(inForce: loaded.inForce, today: asked.today)
      if latest == asked { latest = found }
      loadedFor = found
      if preview == .failed { failure = nil }
      (shown, preview) = (loaded, .ready(loaded.effect))
    case .obstacle(let obstacle):
      clear()
      withdrawn = Self.reason(of: obstacle)
    }
  }
}
