import Testing
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct TodayDayChangeTests {
  private static let night: Int64 = 12 * 3_600_000
  private static let midnight = InventedDay.range.end
  private nonisolated static let locked = SampleError("database is locked")

  private func expectNothing(_ model: TodayModel) {
    #expect(model.input == nil && model.nowState == nil && model.pin == nil)
    #expect(model.totals == nil && model.todayPlaces == nil && model.todayWithoutClient == nil)
  }

  private func shownYesterday() async -> TodayBench {
    var day = InventedDay.ofWork()
    day.add(.pinStarted(clientID: "client-b", projectID: nil), from: .manual, at: "11:59")
    let bench = TodayBench(day)
    await bench.show()
    #expect(bench.model.totals?.isEmpty == false && bench.model.pin != nil)
    bench.model.disappeared()
    bench.now.value = Self.midnight + Self.night
    return bench
  }

  @Test func afterANightNothingOfYesterdayShowsWhileTheLoadRuns() async {
    let bench = await shownYesterday()
    bench.loader.heldCalls.value = [2]
    bench.model.appeared()
    expectNothing(bench.model)
    await bench.untilLoads(2)
    expectNothing(bench.model)
    bench.loader.heldCalls.value = []
    await until { bench.model.input != nil }
    #expect(bench.model.input?.now == bench.now.value && bench.model.totals == [])
  }

  @Test func whetherThereAreClientsStaysKnownOverTheChangeOfTheDay() async {
    let bench = TodayBench(.ofWork())
    #expect(bench.model.hasClients == nil && bench.model.hasActiveClients == nil)
    await bench.show()
    bench.model.disappeared()
    bench.now.value = Self.midnight + Self.night
    bench.loader.day.update { $0.clients = [] }
    bench.loader.heldCalls.value = [2]
    bench.model.appeared()
    await bench.untilLoads(2)
    #expect(bench.model.input == nil)
    #expect(bench.model.hasClients == true && bench.model.hasActiveClients == true)
    bench.loader.heldCalls.value = []
    await until { bench.model.input != nil }
    #expect(bench.model.hasClients == false && bench.model.hasActiveClients == false)
  }

  @Test func afterANightNothingOfYesterdayShowsWhileLoadsFail() async {
    let bench = await shownYesterday()
    bench.loader.failure.value = Self.locked
    bench.model.appeared()
    await until { bench.model.failure != nil }
    #expect(bench.model.failure?.technical == "database is locked")
    expectNothing(bench.model)
  }

  @Test func laterOnTheSameDayWhatWasShownStaysWhileTheLoadRunsAndWhenItFails() async {
    let bench = TodayBench(.ofWork())
    await bench.show()
    let totals = bench.model.totals
    bench.model.disappeared()
    bench.now.value = Self.midnight - 1
    bench.loader.heldCalls.value = [2]
    bench.loader.failuresOfCalls.value = [2: Self.locked]
    bench.model.appeared()
    await bench.untilLoads(2)
    #expect(totals?.isEmpty == false && bench.model.totals == totals)
    bench.loader.heldCalls.value = []
    await until { bench.model.failure != nil }
    #expect(bench.model.failure != nil && bench.model.totals == totals)
  }

  @Test func atMidnightTheFiguresOfTheDayGoWhileAViewShows() async {
    let bench = TodayBench(.ofWork())
    bench.now.value = Self.midnight - 30_000
    await bench.show()
    await until { bench.waits.count(.seconds(30)) == 1 }
    #expect(bench.waits.count(.seconds(30)) == 1 && bench.model.totals?.isEmpty == false)
    bench.now.value = Self.midnight
    bench.loader.heldCalls.value = [2]
    bench.waits.pass(.seconds(30))
    await until { bench.model.input == nil }
    expectNothing(bench.model)
    await bench.passThePace(ofLoad: 1)
    await bench.untilLoads(2)
    expectNothing(bench.model)
    bench.loader.heldCalls.value = []
    await until { bench.model.input != nil }
    #expect(bench.model.input?.now == Self.midnight && bench.model.totals == [])
  }

  @Test(arguments: [nil, locked])
  func aLoadThatEndsAfterMidnightLeavesNothingOfTheDayBefore(failure: SampleError?) async {
    let bench = TodayBench(.ofWork())
    bench.now.value = Self.midnight - 2
    await bench.show()
    bench.now.value = Self.midnight - 1
    bench.loader.heldCalls.value = [2, 3]
    if let failure { bench.loader.failuresOfCalls.value = [2: failure] }
    await bench.passThePace(ofLoad: 1)
    await bench.loader.writes.again()
    await bench.untilLoads(2)
    bench.now.value = Self.midnight
    bench.loader.heldCalls.value = [3]
    await until { bench.model.input == nil }
    expectNothing(bench.model)
    await bench.passThePace(ofLoad: 2)
    await bench.untilLoads(3)
    expectNothing(bench.model)
    bench.loader.heldCalls.value = []
    await until { bench.model.input != nil }
    #expect(bench.model.input?.now == Self.midnight)
  }
}
