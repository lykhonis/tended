import Observation

// One by one: the type `Observation` would hide the module `@Observable` needs.
import struct TrackerCore.ActivityDay
import enum TrackerCore.Assignment
import enum TrackerCore.Calculation
import struct TrackerCore.CalculationInput
import protocol TrackerCore.CalculationLoading
import struct TrackerCore.CalculationResult
import struct TrackerCore.ClientTotal
import enum TrackerCore.ClockMinute
import struct TrackerCore.DayFigures
import struct TrackerCore.FrontSession
import enum TrackerCore.NowState
import struct TrackerCore.Pin
import struct TrackerCore.UnassignedPlace
import struct TrackerCore.UnassignedTime

@MainActor @Observable
final class TodayModel {
  enum FrontState: Equatable {
    case loading, none
    case session(FrontSession)
    case failed
  }

  nonisolated static let pace = Duration.seconds(2)
  private nonisolated static let interval = Duration.milliseconds(ClockMinute.milliseconds)

  private(set) var inFront = FrontState.loading
  private(set) var failure: Explanation?
  private(set) var hasClients: Bool?
  private(set) var hasActiveClients: Bool?
  private var loaded: Load?

  @ObservationIgnored private var viewsShowing = 0
  @ObservationIgnored private var isAskedFor = false
  @ObservationIgnored private var openedAt: Int64?
  @ObservationIgnored private var openedSinceLoadBegan = false
  @ObservationIgnored private var followingChanges: Task<Void, Never>?
  @ObservationIgnored private var loading: Task<Void, Never>?
  @ObservationIgnored private var pacing: Task<Void, Never>?
  @ObservationIgnored private var eachMinute: Task<Void, Never>?

  private let calculation: any CalculationLoading
  private let now: @Sendable () -> Int64
  private let time: LocalTime
  private let pace: Duration
  private let wait: @Sendable (Duration) async throws -> Void
  private let run: @Sendable (CalculationInput) -> CalculationResult
  private let sessionInFront: @Sendable (CalculationInput, Int64) -> FrontSession?

  init(
    calculation: any CalculationLoading, now: @escaping @Sendable () -> Int64, time: LocalTime = LocalTime(),
    pace: Duration = TodayModel.pace,
    wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
    run: @escaping @Sendable (CalculationInput) -> CalculationResult = { Calculation.run($0) },
    sessionInFront: @escaping @Sendable (CalculationInput, Int64) -> FrontSession? = {
      Calculation.sessionInFront($0, ownerTurnedAt: $1)
    }
  ) {
    self.calculation = calculation
    self.now = now
    self.time = time
    self.pace = pace
    self.wait = wait
    self.run = run
    self.sessionInFront = sessionInFront
  }

  deinit {
    eachMinute?.cancel()
    followingChanges?.cancel()
  }

  var input: CalculationInput? { loaded?.input }
  var nowState: NowState? { loaded?.now }
  var totals: [ClientTotal]? { loaded?.figures.totals }
  var todayPlaces: [UnassignedPlace]? { loaded?.figures.places }
  var todayWithoutClient: UnassignedTime? { loaded?.figures.withoutClient }
  var pin: Pin? { loaded?.pin }

  func appeared() {
    viewsShowing += 1
    guard viewsShowing == 1 else { return }
    askForLoad(atOnce: true)
    eachMinute = Task { [weak self, wait, now, time] in
      while (try? await wait(Self.untilTheNextLoad(now: now(), time: time))) != nil { self?.askForLoad() }
    }
  }

  func disappeared() {
    viewsShowing -= 1
    guard viewsShowing == 0 else { return }
    isAskedFor = false
    eachMinute?.cancel()
  }

  func popoverOpened(at moment: Int64) {
    openedAt = moment
    openedSinceLoadBegan = true
    inFront = .loading
    askForLoad(atOnce: true)
  }

  private nonisolated static func untilTheNextLoad(now: Int64, time: LocalTime) -> Duration {
    min(interval, .milliseconds(ActivityDay(containing: now, timeZone: time.timeZone).range.end - now))
  }

  private var isOfAnotherDay: Bool { loaded.map { !$0.figures.isSameDay(at: now()) } ?? false }

  private func askForLoad(atOnce: Bool = false) {
    if isOfAnotherDay { loaded = nil }
    guard viewsShowing > 0 else { return }
    isAskedFor = true
    if atOnce { pacing?.cancel() }
    if loading == nil { loading = Task { await loadWhileAskedFor() } }
  }

  private func loadWhileAskedFor() async {
    while isAskedFor {
      // Before the load, so that no write falls between the two.
      await followChanges()
      guard isAskedFor else { break }
      isAskedFor = false
      let pacing = Task { [wait, pace] in _ = try? await wait(pace) }
      self.pacing = pacing
      await load()
      await pacing.value
    }
    loading = nil
  }

  private func followChanges() async {
    guard followingChanges == nil else { return }
    let changes = await Blocking.run { [calculation] in calculation.changes }
    followingChanges = Task { [weak self] in
      for await _ in changes { self?.askForLoad() }
      self?.followingChanges = nil
    }
  }

  private func load() async {
    openedSinceLoadBegan = false
    let read = await Blocking.run { [calculation, now, time, run, sessionInFront, openedAt] in
      Result {
        let input = try Load.inputOfToday(from: calculation, now: now(), time: time)
        return (load: Load(input, result: run(input)), inFront: openedAt.map { sessionInFront(input, $0) })
      }
    }
    let isOfTheOpening = openedAt != nil && !openedSinceLoadBegan
    switch read {
    case .success(let read):
      loaded = read.load
      hasClients = read.load.input.config.current.hasClients
      hasActiveClients = read.load.input.config.current.hasActiveClients
      failure = nil
      if isOfTheOpening, let found = read.inFront {
        inFront = found.map { FrontState.session($0) } ?? FrontState.none
      }
    case .failure(let error):
      failure = .of(error, otherwise: "The time of today could not be read.")
      if isOfTheOpening { inFront = .failed }
    }
    if isOfAnotherDay { askForLoad() }
  }
}

private struct Load {
  let input: CalculationInput
  let now: NowState
  let figures: DayFigures
  let pin: Pin?

  init(_ input: CalculationInput, result: CalculationResult) {
    self.input = input
    now = result.now
    figures = DayFigures(ofNowIn: input, result: result)
    pin = Assignment.pin(now: input.now, observations: input.observations, appRuns: input.appRuns)
  }

  static func inputOfToday(
    from calculation: any CalculationLoading, now: Int64, time: LocalTime
  ) throws -> CalculationInput {
    let range = ActivityDay(containing: now, timeZone: time.timeZone).range
    let input = try calculation.calculationInput(range: range, now: now, config: nil)
    // A day on which the time zone changed starts and ends elsewhere, and only what was recorded tells where.
    let recorded = DayFigures.dayOfNow(in: input).bounds
    return recorded == range ? input : try calculation.calculationInput(range: recorded, now: now, config: nil)
  }
}
