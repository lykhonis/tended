import Observation

// One by one: the type `Observation` would hide the module `@Observable` needs.
import protocol TrackerCore.CalculationLoading
import enum TrackerCore.ClockMinute
import struct TrackerCore.Correction
import typealias TrackerCore.LocalDay
import protocol TrackerCore.SnapshotStoring
import struct TrackerCore.TimeRange
import struct TrackerCore.ZoneHistory

@MainActor @Observable
final class DayModel {
  nonisolated static let step = 5 * ClockMinute.milliseconds
  private nonisolated static let lengthWhereNothingIs = 12 * step

  private(set) var day: LocalDay
  private(set) var today: LocalDay
  private(set) var failure: Explanation?
  private(set) var changeFailure: Explanation?
  private(set) var selection: DaySelection?
  private(set) var choice: AssignTarget?
  let effect: AssignEffect
  let ruleOffer: RuleOfferModel
  let time: LocalTime

  private var loaded: LoadedDay?
  private var storedRange: Correction?
  private var isRangeNewer = false
  private var isWritingRange = false
  private var place: AssignTarget?
  private var isAside = false

  @ObservationIgnored private var visit = 0
  @ObservationIgnored private var latestLoad = 0
  @ObservationIgnored private var following: Task<Void, Never>?

  private let calculation: any CalculationLoading
  private let actions: Actions
  private let now: @Sendable () -> Int64
  private let wait: @Sendable (Duration) async throws -> Void

  init(
    calculation: any CalculationLoading, snapshots: any SnapshotStoring, actions: Actions, config: any ConfigServing,
    now: @escaping @Sendable () -> Int64, time: LocalTime = LocalTime(),
    wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
  ) {
    self.calculation = calculation
    self.actions = actions
    self.now = now
    self.time = time
    self.wait = wait
    let today = ZoneHistory.day(at: now(), in: time.timeZone)
    (self.today, day) = (today, today)
    effect = AssignEffect(calculation: calculation, snapshots: snapshots, actions: actions)
    ruleOffer = RuleOfferModel(calculation: calculation, snapshots: snapshots, config: config, now: now)
  }

  convenience init(_ app: RunningApp) {
    self.init(
      calculation: app.services.calculation, snapshots: app.services.snapshots, actions: app.actions,
      config: app.services.config, now: app.now)
  }

  deinit { following?.cancel() }

  var content: DayContent? { loaded?.content }
  var isToday: Bool { day >= today }
  var shownPlace: AssignTarget? { isAside ? nil : place }
  var canAssign: Bool { content?.targets.isEmpty == false }
  var canAssignSelection: Bool { canAssign && selection?.scope != nil && !isWriting }
  var canExclude: Bool { selection?.timeOfTheOwner != nil && !isWriting }

  var canUndo: Bool { !undosNewestFirst.isEmpty && !isWriting }

  var undosNewestFirst: [DayUndo] {
    let (range, session) = (storedRange.map(DayUndo.range), assigned.map(DayUndo.session))
    return (isRangeNewer ? [range, session] : [session, range]).compactMap(\.self)
  }

  private var assigned: AssignEffect.Asked? {
    switch effect.state {
    case .assigned(let asked), .reverting(let asked): asked
    case .idle, .loading, .ready, .storing, .refused: nil
    }
  }

  func title(ofSession id: String) -> String { SessionItem.title(loaded?.sessions[id]?.title) }
}

extension DayModel {
  func appeared() {
    renewToday()
    guard following == nil else { return }
    following = Task { [weak self, calculation, wait] in
      while !Task.isCancelled {
        // Before the load, so that no write falls between the two.
        let changes = await Blocking.run { calculation.changes }
        await self?.load()
        for await _ in changes {
          await self?.load()
          try? await wait(TodayModel.pace)
        }
        try? await wait(TodayModel.pace)
      }
    }
  }

  func disappeared() {
    following?.cancel()
    following = nil
  }

  func renewToday() {
    let present = ZoneHistory.day(at: now(), in: time.timeZone)
    if present != today { today = present }
    ruleOffer.renewToday()
  }

  func show(_ day: LocalDay) {
    renewToday()
    guard day != self.day, day <= today else { return }
    self.day = day
    visit += 1
    latestLoad += 1
    (loaded, failure, changeFailure, selection, choice, storedRange) = (nil, nil, nil, nil, nil, nil)
    leaveAssignment()
    if following != nil { tryAgain() }
  }

  func tryAgain() { Task { await load() } }

  private func load() async {
    renewToday()
    latestLoad += 1
    let (number, asked) = (latestLoad, day)
    let read = await Blocking.run { [calculation, day, moment = now(), zone = time.timeZone] in
      Result { try LoadedDay.load(day, from: calculation, now: moment, zone: zone) }
    }
    guard number == latestLoad, asked == day else { return }
    switch read {
    case .success(let day):
      (loaded, failure) = (day, nil)
      if let row = selection?.row, !day.content.rows.contains(row) { (selection, choice) = (nil, nil) }
      if let choice, !day.content.targets.contains(choice) { self.choice = nil }
      ruleOffer.follow(day.input.config.inForce)
    case .failure(let error): failure = .of(error, otherwise: "The day could not be read.")
    }
  }
}

extension DayModel {
  func drop(_ sessionIDs: [String], on target: AssignTarget) -> Bool {
    sessionIDs.first.map { ask($0, to: target) } ?? false
  }

  func assign(_ scope: Actions.Scope, to target: AssignTarget) async {
    switch scope {
    case .session(let id): _ = ask(id, to: target)
    case .time, .sessionDuring:
      guard canAssign(scope, to: target) else { return }
      await store(actions.assignment(of: scope, to: target.clientID, projectID: target.projectID))
    }
  }

  func assignSelection(to target: AssignTarget) async {
    if let scope = selection?.scope { await assign(scope, to: target) }
  }

  func exclude() async {
    guard let range = selection?.timeOfTheOwner, content?.holds(.time(range)) == true else { return }
    await store(actions.exclusion(of: .time(range)))
  }

  func undo() async {
    if let newest = undosNewestFirst.first { await undo(newest) }
  }

  func undo(_ undo: DayUndo) async {
    guard undosNewestFirst.contains(undo) else { return }
    switch undo {
    case .session: await undoSession()
    case .range(let correction): await revert(correction)
    }
  }

  func undoSession() async {
    guard !isWriting else { return }
    await effect.undo()
    if effect.state == .idle { ruleOffer.dismiss() }
    showWhatFailed()
  }

  func assignShown() async {
    guard !isWriting else { return }
    await effect.assign()
    if case .assigned(let asked) = effect.state {
      isRangeNewer = false
      if let place = shownPlace, let loaded {
        ruleOffer.offer(for: asked.correction.sessionID.flatMap { loaded.sessions[$0] }, to: place, in: loaded.input)
      }
    }
    showWhatFailed()
  }

  func cancelAssignment() {
    effect.cancel()
    showWhatFailed()
  }

  func saveRule() async {
    await ruleOffer.save()
    showWhatFailed()
  }

  func declineRule() {
    ruleOffer.dismiss()
    showWhatFailed()
  }

  func dismissFailure() { changeFailure = nil }

  func putAside(_ target: AssignTarget) {
    guard target == place else { return }
    switch effect.state {
    case .idle, .loading, .ready, .refused: effect.cancel()
    case .storing, .assigned, .reverting: isAside = true
    }
    ruleOffer.dismiss()
    forgetPlaceOnceDone()
  }

  private var isWriting: Bool {
    isWritingRange || ruleOffer.isSaving || effect.isWriting
  }

  private func canAssign(_ scope: Actions.Scope, to target: AssignTarget) -> Bool {
    guard let content, !isWriting else { return false }
    return content.targets.contains(target) && content.holds(scope)
  }

  private func ask(_ sessionID: String, to target: AssignTarget) -> Bool {
    guard let loaded, canAssign(.session(sessionID), to: target) else { return false }
    ruleOffer.dismiss()
    (place, isAside, changeFailure, choice) = (target, false, nil, nil)
    effect.ask(
      actions.assignment(of: .session(sessionID), to: target.clientID, projectID: target.projectID),
      sessionTitle: loaded.sessions[sessionID]?.title, in: loaded.input)
    return true
  }

  private func leaveAssignment() {
    effect.cancel()
    ruleOffer.dismiss()
    isAside = true
    forgetPlaceOnceDone()
  }

  private func forgetPlaceOnceDone() {
    if effect.state == .idle, effect.failure == nil, ruleOffer.isEmpty { (place, isAside) = (nil, false) }
  }

  private func showWhatFailed() {
    forgetPlaceOnceDone()
    if hasFailed { isAside = false }
  }

  private var hasFailed: Bool {
    if case .refused = effect.state { return true }
    return effect.failure != nil || ruleOffer.failure != nil || ruleOffer.withdrawn != nil
  }

  private func store(_ correction: Correction) async {
    guard !isWriting else { return }
    let (visit, stored) = (visit, selection)
    (isWritingRange, changeFailure, choice) = (true, nil, nil)
    defer { isWritingRange = false }
    do {
      try await actions.store(correction)
      guard visit == self.visit else { return }
      (storedRange, isRangeNewer) = (correction, true)
      if selection == stored { selection?.range = nil }
    } catch {
      changeFailure = .of(error, otherwise: "The change could not be stored.")
    }
  }

  private func revert(_ correction: Correction) async {
    guard !isWriting else { return }
    (isWritingRange, changeFailure) = (true, nil)
    defer { isWritingRange = false }
    do {
      try await actions.revert(correction)
      storedRange = nil
    } catch {
      changeFailure = .of(error, otherwise: "The change could not be undone.")
    }
  }
}

extension DayModel {
  func select(_ range: TimeRange?, on row: DayRow) {
    selection = DaySelection(row: row, range: range)
    choice = nil
  }

  func startChoosing() -> Bool {
    guard canAssignSelection else { return false }
    choice = content?.targets.first
    return choice != nil
  }

  func stopChoosing() { choice = nil }

  func press(_ key: DayKey) -> Bool {
    guard let content else { return false }
    if let choice { return press(key, whileChoosing: choice, of: content.targets) }
    switch key {
    case .up: return selectRow(-1, in: content)
    case .down: return selectRow(1, in: content)
    case .left: return changeRange(in: content) { $0.moved(by: -Self.step, within: $1) }
    case .right: return changeRange(in: content) { $0.moved(by: Self.step, within: $1) }
    case .extendLeft:
      return changeRange(in: content) { $0.extended(by: -Self.step, atLeast: Self.step, within: $1) }
    case .extendRight:
      return changeRange(in: content) { $0.extended(by: Self.step, atLeast: Self.step, within: $1) }
    case .choose: return startChoosing()
    case .exclude: return begin(if: canExclude) { await $0.exclude() }
    case .escape:
      defer { selection = nil }
      return selection != nil
    }
  }

  private func press(_ key: DayKey, whileChoosing choice: AssignTarget, of targets: [AssignTarget]) -> Bool {
    switch key {
    case .up: self.choice = targets.neighbour(of: choice, -1)
    case .down: self.choice = targets.neighbour(of: choice, 1)
    case .choose:
      self.choice = nil
      return begin { await $0.assignSelection(to: choice) }
    case .escape: self.choice = nil
    case .left, .right, .extendLeft, .extendRight, .exclude: return false
    }
    return true
  }

  private func begin(if isPossible: Bool = true, _ work: @escaping @MainActor (DayModel) async -> Void) -> Bool {
    if isPossible { Task.immediate { await work(self) } }
    return isPossible
  }

  private func selectRow(_ step: Int, in content: DayContent) -> Bool {
    let rows = content.rows
    guard let next = selection.map({ rows.neighbour(of: $0.row, step) }) ?? rows.first else { return false }
    if next != selection?.row { select(nil, on: next) }
    return true
  }

  private func changeRange(in content: DayContent, _ change: (TimeRange, TimeRange) -> TimeRange) -> Bool {
    guard let selection else { return false }
    let first = content.firstTime(of: selection.row)
    let start = TimeRange(start: content.range.start, end: content.range.start + Self.lengthWhereNothingIs)
    self.selection?.range = selection.range.map { change($0, content.range) } ?? first ?? start
    return true
  }
}

extension Array where Element: Equatable {
  fileprivate func neighbour(of element: Element, _ step: Int) -> Element? {
    firstIndex(of: element).map { self[Swift.min(Swift.max($0 + step, 0), count - 1)] } ?? first
  }
}
