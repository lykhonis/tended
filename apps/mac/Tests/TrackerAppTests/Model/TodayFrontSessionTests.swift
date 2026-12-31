import Testing

@testable import TrackerApp
@testable import TrackerCore

@MainActor @Suite struct TodayFrontSessionTests {
  typealias State = TodayModel.FrontState

  private static func dayOfTwoSessions() -> InventedDay {
    var day = InventedDay()
    day.seen("ses-1", in: "/work/a", title: "Site copy")
    day.seen("ses-2", in: "/work/a", title: "Site layout")
    day.seen("ses-b", in: "/work/b")
    return day
  }

  private static func dayWithAChange() -> InventedDay {
    var day = dayOfTwoSessions()
    day.inFront("ses-1", from: "11:00", until: "11:30")
    day.inFront("ses-2", from: "11:31", until: "12:00")
    return day
  }

  private let copy = State.session(FrontSession(sessionID: "ses-1", title: "Site copy"))
  private let layout = State.session(FrontSession(sessionID: "ses-2", title: "Site layout"))
  private let first = InventedDay.at("11:30")
  private let second = InventedDay.at("12:00")

  private func core(_ day: InventedDay, at moment: Int64) -> State {
    Calculation.sessionInFront(day.input(), ownerTurnedAt: moment).map(State.session) ?? State.none
  }

  private func opened(_ day: InventedDay, at moment: Int64) async -> TodayBench {
    let bench = TodayBench(day)
    bench.model.popoverOpened(at: moment)
    bench.model.appeared()
    await until { bench.model.inFront != .loading }
    return bench
  }

  @Test func itIsLoadingUntilThePopoverOpenedAndItsLoadEnded() async {
    let bench = TodayBench(Self.dayWithAChange())
    #expect(bench.model.inFront == .loading)
    await bench.show()
    #expect(bench.model.inFront == .loading && bench.frontAskedOnMainThread.value.isEmpty)
    bench.loader.isHeld.value = true
    bench.model.popoverOpened(at: first)
    await bench.untilLoads(2)
    #expect(bench.model.inFront == .loading)
    bench.loader.isHeld.value = false
    await until { bench.model.inFront != .loading }
    #expect(bench.model.inFront == copy && copy == core(Self.dayWithAChange(), at: first))
  }

  @Test func aLoadThatFollowsGivesTheValueOfTheSameMoment() async {
    let bench = await opened(Self.dayWithAChange(), at: first)
    #expect(bench.model.inFront == copy)
    bench.loader.day.update { $0.seen("ses-1", in: "/work/a", title: "Told later", at: "11:59") }
    await bench.passThePace(ofLoad: 1)
    await bench.loader.writes.again()
    await until { bench.frontAskedOnMainThread.value.count == 2 && bench.waits.count(TodayBench.pace) == 2 }
    await bench.passThePace(ofLoad: 2)
    await bench.loader.writes.again()
    await bench.untilLoads(3)
    #expect(bench.model.inFront == copy)
  }

  @Test func aSecondOpeningNeverGivesTheSessionOfTheFirst() async {
    let bench = await opened(Self.dayWithAChange(), at: first)
    #expect(bench.model.inFront == copy)
    bench.loader.isHeld.value = true
    bench.model.popoverOpened(at: second)
    #expect(bench.model.inFront == .loading)
    await bench.untilLoads(2)
    #expect(bench.model.inFront == .loading)
    bench.loader.isHeld.value = false
    await until { bench.model.inFront != .loading }
    #expect(bench.model.inFront == layout)
  }

  @Test func aLoadThatBeganBeforeTheOpeningSetsNothingOfIt() async {
    let bench = TodayBench(Self.dayWithAChange())
    bench.model.popoverOpened(at: first)
    bench.loader.heldCalls.value = [1, 2]
    bench.model.appeared()
    await bench.untilLoads(1)
    bench.model.popoverOpened(at: second)
    bench.loader.heldCalls.value = [2]
    await bench.untilLoads(2)
    #expect(bench.model.input != nil && bench.model.inFront == .loading)
    bench.loader.heldCalls.value = []
    await until { bench.model.inFront != .loading }
    #expect(bench.model.inFront == layout && bench.loads == 2)
  }

  @Test func aLoadFromBeforeTheOpeningThatFailsLeavesItLoading() async {
    let bench = TodayBench(Self.dayWithAChange())
    bench.loader.heldCalls.value = [1, 2]
    bench.loader.failuresOfCalls.value = [1: SampleError("database is locked")]
    bench.model.appeared()
    await bench.untilLoads(1)
    bench.model.popoverOpened(at: second)
    bench.loader.heldCalls.value = [2]
    await bench.untilLoads(2)
    #expect(bench.model.failure?.technical == "database is locked" && bench.model.inFront == .loading)
    bench.loader.heldCalls.value = []
    await until { bench.model.inFront != .loading }
    #expect(bench.model.inFront == layout && bench.model.failure == nil)
  }

  @Test func anOpeningInsideThePaceLoadsAtOnce() async {
    let bench = await opened(Self.dayWithAChange(), at: first)
    bench.model.popoverOpened(at: second)
    await bench.untilLoads(2)
    await until { bench.model.inFront != .loading }
    #expect(bench.model.inFront == layout)
  }

  @Test func aLoadThatFailsSaysSoUntilOneSucceeds() async {
    let bench = TodayBench(Self.dayWithAChange())
    bench.loader.failure.value = SampleError("database is locked")
    bench.model.popoverOpened(at: first)
    bench.model.appeared()
    await until { bench.model.inFront != .loading }
    #expect(bench.model.inFront == .failed)
    #expect(bench.model.failure?.technical == "database is locked")
    bench.loader.failure.value = nil
    await bench.passThePace(ofLoad: 1)
    await bench.loader.writes.again()
    await until { bench.model.inFront != .failed }
    #expect(bench.model.inFront == copy && bench.model.failure == nil)
  }

  @Test func theInputIsThatOfTheLastLoad() async {
    let bench = await opened(Self.dayWithAChange(), at: first)
    #expect(bench.model.input == Self.dayWithAChange().input())
    bench.now.value += 1000
    await bench.passThePace(ofLoad: 1)
    await bench.loader.writes.again()
    await until { bench.model.input?.now == bench.now.value }
    #expect(bench.model.input == Self.dayWithAChange().input(now: bench.now.value))
  }

  private func expect(_ sessionID: String?, _ day: InventedDay, at clock: String = "12:00") async {
    let moment = InventedDay.at(clock)
    let bench = await opened(day, at: moment)
    #expect(bench.model.inFront == core(day, at: moment))
    if case .session(let session) = bench.model.inFront {
      #expect(session.sessionID == sessionID)
    } else {
      #expect(bench.model.inFront == State.none && sessionID == nil)
    }
  }

  @Test func aSessionInFrontWithInput() async {
    var day = Self.dayOfTwoSessions()
    day.inFront("ses-b", from: "11:30", until: "12:00")
    day.input(from: "11:30", until: "12:00")
    await expect("ses-b", day)
  }

  @Test func theSecondSessionOfAClientInFrontWithoutInputAfterAPromptInTheFirst() async {
    var day = Self.dayOfTwoSessions()
    day.inFront("ses-1", from: "11:50", until: "11:58")
    day.input(from: "11:50", until: "11:58")
    day.add(.promptSent(messageID: "msg-1", automation: false), session: "ses-1", at: "11:58")
    day.view("ses-2", at: "11:59")
    await expect("ses-2", day)
  }

  @Test func aWaitForAnAgent() async {
    var day = Self.dayOfTwoSessions()
    day.inFront("ses-1", from: "11:50", until: "12:00")
    day.input(from: "11:50", until: "11:52")
    day.add(.promptSent(messageID: "msg-1", automation: false), session: "ses-1", at: "11:52")
    day.agent("ses-1", from: "11:52", until: "12:00", isOver: false)
    #expect(Calculation.run(day.input()).attention.last?.kind == .attendedWait)
    await expect("ses-1", day)
  }

  @Test func aPinOnAnotherClient() async {
    var day = Self.dayOfTwoSessions()
    day.inFront("ses-1", from: "11:30", until: "12:00")
    day.input(from: "11:30", until: "12:00")
    day.add(.pinStarted(clientID: "client-b", projectID: nil), from: .manual, at: "11:40")
    #expect(Calculation.run(day.input()).now == .client(clientID: "client-b", projectID: nil))
    await expect("ses-1", day)
  }

  @Test func elsewhere() async {
    var day = Self.dayOfTwoSessions()
    day.inFront("ses-1", from: "11:30", until: "11:40")
    day.view("ses-1", .notFocused, at: "11:40")
    day.input(from: "11:30", until: "12:00")
    #expect(Calculation.run(day.input()).now == .unassigned(.otherApps))
    await expect(nil, day)
  }

  @Test func idleWithAFocusedTerminal() async {
    var day = Self.dayOfTwoSessions()
    day.inFront("ses-1", from: "11:00", until: "12:00")
    day.input(from: "11:00", until: "11:05")
    #expect(Calculation.run(day.input()).now == .idle)
    await expect("ses-1", day)
  }
}
