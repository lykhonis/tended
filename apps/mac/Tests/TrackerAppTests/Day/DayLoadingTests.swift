import Observation
import Testing
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct DayLoadingTests {
  @Test func itLoadsTheDayThatShowsAndNoMoreOffTheMainThread() async {
    let bench = DayBench()
    #expect(bench.model.day == InventedDay.day && bench.model.content == nil)
    await bench.show()
    #expect(
      bench.loader.calls.value == [
        .init(range: InventedDay.range, now: InventedDay.at("12:00"), isOnMainThread: false)
      ])
    #expect(bench.loader.changesTakenOnMainThread.value == [false])
    #expect(bench.model.content?.range == InventedDay.range && bench.model.failure == nil)
  }

  @Test func anotherDayShowsPlaceholdersUntilItIsLoaded() async {
    let bench = DayBench()
    await bench.show()
    bench.loader.isHeld.value = true
    bench.model.show("2026-01-14")
    #expect(bench.model.day == "2026-01-14" && bench.model.content == nil)
    bench.loader.isHeld.value = false
    await until { bench.model.content != nil }
    let day = TimeRange(start: InventedDay.range.start - 86_400_000, end: InventedDay.range.start)
    #expect(bench.loader.calls.value.last?.range == day && bench.loader.calls.value.count == 2)
    #expect(bench.model.content?.range == day)
  }

  @Test func ofTwoDaysTheLastAskedForShowsAlsoWhenTheFirstEndsLast() async {
    let bench = DayBench()
    await bench.show()
    bench.loader.heldCalls.value = [2]
    bench.model.show("2026-01-13")
    await until { bench.loader.calls.value.count == 2 }
    bench.model.show("2026-01-14")
    await until { bench.model.content != nil }
    let shown = bench.model.content
    bench.loader.heldCalls.value = []
    for _ in 0..<50 { await Task.yield() }
    #expect(bench.model.day == "2026-01-14" && bench.model.content == shown)
  }

  @Test func noDayAfterTodayShows() async {
    let bench = DayBench()
    await bench.show()
    #expect(bench.model.isToday)
    bench.model.show("2026-01-16")
    #expect(bench.model.day == InventedDay.day && bench.model.content != nil)
    bench.model.show("2026-01-10")
    #expect(!bench.model.isToday)
  }

  @Test func aWriteLoadsTheDayAgainAndTheLanesStayMeanwhile() async {
    let bench = DayBench()
    await bench.show()
    var day = InventedDay.ofWork()
    day.clients = []
    bench.loader.day.value = day
    await bench.loader.writes.again()
    #expect(bench.model.content?.hasClients == false && bench.loader.calls.value.count == 2)
  }

  @Test func aViewThatIsGoneLoadsNothingUntilItShowsAgain() async {
    let bench = DayBench()
    await bench.show()
    bench.model.disappeared()
    for _ in 0..<50 { await Task.yield() }
    #expect(bench.loader.calls.value.count == 1)
    bench.model.appeared()
    await until { bench.loader.calls.value.count > 1 }
    #expect(bench.loader.calls.value.count > 1)
    bench.model.disappeared()
  }

  @Test func aLoadThatThrowsShowsItsFailureUntilOneSucceeds() async {
    let bench = DayBench()
    bench.loader.failure.value = SampleError("database is locked")
    bench.model.appeared()
    await until { bench.model.failure != nil }
    #expect(
      bench.model.failure == Explanation(text: "The day could not be read.", technical: "database is locked"))
    #expect(bench.model.content == nil)
    bench.loader.failure.value = nil
    bench.model.tryAgain()
    await until { bench.model.content != nil }
    #expect(bench.model.content != nil && bench.model.failure == nil)
  }

  @Test func theDayIsThatOfTheZoneThatWasRecorded() async throws {
    var day = InventedDay()
    day.add(.timezoneChanged(identifier: "Etc/GMT+2"), from: .presence, at: "00:00:01")
    let bench = DayBench(day)
    await bench.show()
    let zones = Facts.zones(observations: day.observations)
    let range = try #require(zones.range(from: InventedDay.day, to: InventedDay.day))
    #expect(range != InventedDay.range && bench.model.content?.range == range)
    #expect(bench.loader.calls.value.map(\.range) == [InventedDay.range, range])
  }

  private func changes(_ read: @escaping @MainActor () -> Void) -> SharedValue<Bool> {
    let changed = SharedValue(false)
    withObservationTracking(read) { changed.value = true }
    return changed
  }

  @Test(arguments: [true, false]) func afterMidnightALoadAndAnOpeningTellTheViewThatTodayIsAnother(opens: Bool) async {
    let bench = DayBench()
    await bench.show()
    if opens { bench.model.disappeared() }
    let changed = changes { _ = bench.model.isToday }
    bench.now.value += 86_400_000
    if opens { bench.model.appeared() } else { await bench.loader.writes.again() }
    #expect(changed.value && !bench.model.isToday && bench.model.day == InventedDay.day)
  }

  @Test func aLateLoadIsNotShownUnderAnotherDay() async {
    let bench = DayBench()
    bench.loader.heldCalls.value = [1]
    bench.model.appeared()
    await until { bench.loader.calls.value.count == 1 }
    bench.model.disappeared()
    bench.model.show("2026-01-14")
    bench.loader.heldCalls.value = []
    await until { bench.loadsThatEnded.value == 1 }
    #expect(bench.loadsThatEnded.value == 1 && bench.model.content == nil)
  }
}
