import TrackerCore

@testable import TrackerApp

@MainActor struct AssignEffectBench {
  let loader: FakeLoader
  let corrections: FakeCorrections
  let snapshots = FakeSnapshots()
  let now = SharedValue(InventedDay.at("12:00"))
  let actions: Actions
  let effect: AssignEffect

  init(_ day: InventedDay = .ofWork()) {
    loader = FakeLoader(day)
    corrections = FakeCorrections(day.corrections, config: day.input().config)
    actions = Actions(corrections: corrections, observations: FakeStore(), now: { [now] in now.value })
    effect = AssignEffect(calculation: loader, snapshots: snapshots, actions: actions)
  }

  var input: CalculationInput { loader.day.value.input(now: now.value) }

  func assignment(of session: String = "ses-tools", to clientID: String = "client-b") -> Correction {
    actions.assignment(of: .session(session), to: clientID)
  }

  func ask(_ correction: Correction) { effect.ask(correction, sessionTitle: "Tidy up", in: input) }

  func untilReady(_ correction: Correction) async -> (asked: AssignEffect.Asked, effect: AssignEffect.Effect)? {
    ask(correction)
    await until { effect.state.effect != nil }
    return effect.state.effect.map { (AssignEffect.Asked(correction: correction, sessionTitle: "Tidy up"), $0) }
  }

  func untilAssigned(_ correction: Correction) async -> AssignEffect.Asked? {
    let ready = await untilReady(correction)
    await effect.assign()
    return ready?.asked
  }

  func whileTheStoreIsHeld(_ write: @escaping @MainActor () async -> Void, _ steps: () -> Void) async {
    let calls = corrections.calls.value.count
    corrections.isHeld.value = true
    let writing = Task.immediate { await write() }
    steps()
    await until { corrections.calls.value.count == calls + 1 }
    steps()
    corrections.isHeld.value = false
    await writing.value
  }

  func untilADroppedLoadIsOver(loads: Int) async {
    await until { snapshots.calls.value.count == loads }
    for _ in 0..<50 { await Task.yield() }
  }
}

extension AssignEffect.State {
  var effect: AssignEffect.Effect? {
    switch self {
    case .ready(_, let effect), .storing(_, let effect): effect
    case .idle, .loading, .assigned, .reverting, .refused: nil
    }
  }
}

extension InventedDay {
  mutating func work(on session: String, from start: String, until end: String) {
    inFront(session, from: start, until: end)
    input(from: start, until: end)
    view(session, .notFocused, at: end)
  }

  static func ofTwoDays(isFirstRecorded: Bool = true) -> InventedDay {
    var day = InventedDay()
    day.appRuns = [AppRun(startedAt: at("08:00"), lastAliveAt: at("36:00"), stoppedAt: nil)]
    day.seen("ses-tools", in: "/play/tools", title: "Tidy up", at: isFirstRecorded ? "08:30" : "32:30")
    if isFirstRecorded { day.work(on: "ses-tools", from: "09:00", until: "10:00") }
    day.work(on: "ses-tools", from: "33:00", until: "34:00")
    return day
  }
}
