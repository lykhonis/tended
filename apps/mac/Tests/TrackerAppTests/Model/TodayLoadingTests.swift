import Foundation
import Synchronization
import Testing
import TrackerCore

@testable import TrackerApp

final class FakeLoader: CalculationLoading {
  struct Call: Equatable {
    let range: TimeRange
    let now: Int64
    let isOnMainThread: Bool
  }

  let day: SharedValue<InventedDay>
  let calls = SharedValue<[Call]>([])
  let changesTakenOnMainThread = SharedValue<[Bool]>([])
  let isHeld = SharedValue(false)
  let heldCalls = SharedValue<Set<Int>>([])
  let failure = SharedValue<SampleError?>(nil)
  let failuresOfCalls = SharedValue<[Int: SampleError]>([:])
  let endsChangesAtTheNextWrite = SharedValue(false)
  let endedChanges = SharedValue(0)
  let writes = Looks()

  init(_ day: InventedDay = InventedDay()) { self.day = SharedValue(day) }

  var changes: AsyncStream<Void> {
    changesTakenOnMainThread.update { $0.append(Thread.isMainThread) }
    return AsyncStream(unfolding: { [writes, endsChangesAtTheNextWrite, endedChanges] in
      let write: Void? = try? await writes.next()
      guard write == nil || endsChangesAtTheNextWrite.value else { return write }
      endsChangesAtTheNextWrite.value = false
      endedChanges.update { $0 += 1 }
      return nil
    })
  }

  func calculationInput(range: TimeRange, now: Int64, config: ConfigHistory?) throws -> CalculationInput {
    calls.update { $0.append(Call(range: range, now: now, isOnMainThread: Thread.isMainThread)) }
    let number = calls.value.count
    let input = day.value.input(range: range, now: now)
    hold { isHeld.value || heldCalls.value.contains(number) }
    if let failure = failuresOfCalls.value[number] ?? failure.value { throw failure }
    return input
  }
}

final class HeldWaits: Sendable {
  private let begun = Mutex<[Duration: Int]>([:])
  private let cancelled = Mutex<[Duration: Int]>([:])
  private let held = Mutex<[Duration: [AsyncStream<Void>.Continuation]]>([:])

  func wait(_ length: Duration) async throws {
    let (end, waiting) = AsyncStream.makeStream(of: Void.self)
    held.withLock { $0[length, default: []].append(waiting) }
    begun.withLock { $0[length, default: 0] += 1 }
    for await _ in end {}
    guard Task.isCancelled else { return }
    cancelled.withLock { $0[length, default: 0] += 1 }
    throw CancellationError()
  }

  func count(_ length: Duration) -> Int { begun.withLock { $0[length] ?? 0 } }

  func cancelledCount(_ length: Duration) -> Int { cancelled.withLock { $0[length] ?? 0 } }

  func pass(_ length: Duration) {
    for waiting in held.withLock({ $0.removeValue(forKey: length) ?? [] }) { waiting.finish() }
  }
}

@MainActor struct TodayBench {
  static let pace = Duration.seconds(2)
  static let minute = Duration.seconds(60)

  let loader: FakeLoader
  let waits = HeldWaits()
  let now = SharedValue(InventedDay.at("12:00"))
  let ranOnMainThread = SharedValue<[Bool]>([])
  let frontAskedOnMainThread = SharedValue<[Bool]>([])
  let model: TodayModel

  init(_ day: InventedDay = InventedDay(), timeZone: TimeZone = .gmt) {
    loader = FakeLoader(day)
    model = TodayModel(
      calculation: loader, now: { [now] in now.value }, time: LocalTime(timeZone: timeZone), pace: Self.pace,
      wait: waits.wait,
      run: { [ranOnMainThread] input in
        ranOnMainThread.update { $0.append(Thread.isMainThread) }
        return Calculation.run(input)
      },
      sessionInFront: { [frontAskedOnMainThread] input, moment in
        frontAskedOnMainThread.update { $0.append(Thread.isMainThread) }
        return Calculation.sessionInFront(input, ownerTurnedAt: moment)
      })
  }

  var loads: Int { loader.calls.value.count }

  func untilLoads(_ count: Int) async {
    await until { loads == count && waits.count(Self.pace) == count }
    #expect(loads == count)
  }

  func passThePace(ofLoad count: Int) async {
    await until { waits.count(Self.pace) == count }
    waits.pass(Self.pace)
  }

  func show() async {
    model.appeared()
    await until { model.input != nil }
  }
}

@MainActor @Suite struct TodayLoadingTests {
  @Test func nothingOfItRunsOnTheMainThread() async {
    let bench = TodayBench()
    bench.model.popoverOpened(at: bench.now.value)
    await bench.show()
    #expect(bench.loader.calls.value.map(\.isOnMainThread) == [false])
    #expect(bench.loader.changesTakenOnMainThread.value == [false])
    #expect(bench.ranOnMainThread.value == [false])
    #expect(bench.frontAskedOnMainThread.value == [false])
  }

  @Test func theRangeIsTheLocalDayOfNow() async {
    let bench = TodayBench()
    await bench.show()
    #expect(bench.loader.calls.value.map(\.range) == [InventedDay.range])
    #expect(bench.loader.calls.value.map(\.now) == [InventedDay.at("12:00")])
    bench.now.value += 86_400_000
    await bench.passThePace(ofLoad: 1)
    await bench.loader.writes.again()
    await bench.untilLoads(2)
    let nextDay = TimeRange(start: InventedDay.range.start + 86_400_000, end: InventedDay.range.end + 86_400_000)
    #expect(bench.loader.calls.value.last?.range == nextDay)
  }

  @Test func onADayWithAnotherTimeZoneBeforeNowTheWholeDayIsLoaded() async throws {
    var day = InventedDay()
    day.add(.timezoneChanged(identifier: "Etc/GMT+5"), from: .presence, at: "11:00")
    let bench = TodayBench(day, timeZone: try #require(TimeZone(identifier: "Etc/GMT+5")))
    await bench.show()
    let end = InventedDay.range.end + 5 * 3_600_000
    #expect(
      bench.loader.calls.value.map(\.range) == [
        TimeRange(start: InventedDay.range.start + 5 * 3_600_000, end: end),
        TimeRange(start: InventedDay.range.start, end: end),
      ])
    #expect(bench.ranOnMainThread.value == [false])
  }

  @Test func aLoadIsMadeOnlyWhileSomethingShows() async {
    let bench = TodayBench()
    #expect(bench.loader.changesTakenOnMainThread.value.isEmpty)
    await bench.show()
    #expect(bench.loads == 1)
    bench.model.disappeared()
    await bench.passThePace(ofLoad: 1)
    await bench.loader.writes.again()
    await bench.loader.writes.again()
    #expect(bench.loads == 1)
    bench.model.appeared()
    await bench.untilLoads(2)
    await bench.passThePace(ofLoad: 2)
    await bench.loader.writes.again()
    await bench.untilLoads(3)
    #expect(bench.loader.changesTakenOnMainThread.value.count == 1)
  }

  @Test func theFirstViewThatShowsLoadsAtOnceAlsoInsideThePace() async {
    let bench = TodayBench()
    await bench.show()
    bench.model.disappeared()
    bench.model.appeared()
    await bench.untilLoads(2)
  }

  @Test func withOneOfTwoViewsGoneTheLoadsGoOn() async {
    let bench = TodayBench()
    await bench.show()
    bench.model.appeared()
    bench.model.disappeared()
    await bench.passThePace(ofLoad: 1)
    await bench.loader.writes.again()
    await bench.untilLoads(2)
    bench.model.disappeared()
    await bench.passThePace(ofLoad: 2)
    await bench.loader.writes.again()
    #expect(bench.loads == 2)
  }

  @Test func threeWritesInsideThePaceGiveOneLoadAfterIt() async {
    let bench = TodayBench()
    await bench.show()
    for _ in 0..<3 { await bench.loader.writes.again() }
    #expect(bench.loads == 1)
    await bench.passThePace(ofLoad: 1)
    await bench.untilLoads(2)
    await bench.passThePace(ofLoad: 2)
    await bench.loader.writes.again()
    await bench.untilLoads(3)
  }

  @Test func whatIsAskedForWhileALoadRunsIsLoadedOnceAfterwards() async {
    let bench = TodayBench()
    bench.loader.isHeld.value = true
    bench.model.appeared()
    await bench.untilLoads(1)
    for _ in 0..<2 { await bench.loader.writes.again() }
    bench.waits.pass(TodayBench.pace)
    #expect(bench.loads == 1)
    bench.loader.isHeld.value = false
    await bench.untilLoads(2)
    await bench.passThePace(ofLoad: 2)
    await bench.loader.writes.again()
    await bench.untilLoads(3)
  }

  @Test func aLoadThatWaitsWhenTheLastViewGoesIsNotMade() async {
    let bench = TodayBench()
    await bench.show()
    await bench.loader.writes.again()
    bench.model.disappeared()
    bench.now.value = InventedDay.at("12:01")
    await bench.passThePace(ofLoad: 1)
    for _ in 0..<3 { await bench.loader.writes.again() }
    #expect(bench.loads == 1)
    bench.now.value = InventedDay.at("12:02")
    bench.model.appeared()
    await bench.untilLoads(2)
    #expect(bench.loader.calls.value.map(\.now) == [InventedDay.at("12:00"), InventedDay.at("12:02")])
  }

  @Test func theMinutesAndTheReaderOfTheChangesEndWithTheModel() async {
    let loader = FakeLoader()
    let waits = HeldWaits()
    var model: TodayModel? = TodayModel(
      calculation: loader, now: { InventedDay.at("12:00") }, time: LocalTime(timeZone: .gmt), pace: TodayBench.pace,
      wait: waits.wait)
    model?.appeared()
    await until { model?.input != nil && waits.count(TodayBench.minute) == 1 && waits.count(TodayBench.pace) == 1 }
    waits.pass(TodayBench.pace)
    model = nil
    await until { waits.cancelledCount(TodayBench.minute) == 1 && loader.endedChanges.value == 1 }
    #expect(waits.cancelledCount(TodayBench.minute) == 1)
    #expect(loader.endedChanges.value == 1)
  }

  @Test func changesThatEndedAreTakenAgainByAFirstView() async {
    let bench = TodayBench()
    await bench.show()
    bench.loader.endsChangesAtTheNextWrite.value = true
    let lastWrite = Task { await bench.loader.writes.again() }
    await until { bench.loader.endedChanges.value == 1 }
    await until {
      bench.model.disappeared()
      bench.model.appeared()
      return bench.loader.changesTakenOnMainThread.value.count == 2
    }
    #expect(bench.loader.changesTakenOnMainThread.value == [false, false])
    await lastWrite.value
    await until { bench.loads == bench.waits.count(TodayBench.pace) }
    let loads = bench.loads
    await bench.loader.writes.again()
    bench.waits.pass(TodayBench.pace)
    await until { bench.loads > loads }
    #expect(bench.loads > loads)
  }

  @Test func eachMinuteGivesALoadAndNoneOnceNothingShows() async {
    let bench = TodayBench()
    await bench.show()
    await bench.passThePace(ofLoad: 1)
    await until { bench.waits.count(TodayBench.minute) == 1 }
    bench.waits.pass(TodayBench.minute)
    await bench.untilLoads(2)
    await until { bench.waits.count(TodayBench.minute) == 2 }
    bench.model.disappeared()
    await bench.passThePace(ofLoad: 2)
    bench.waits.pass(TodayBench.minute)
    await bench.loader.writes.again()
    #expect(bench.loads == 2 && bench.waits.count(TodayBench.minute) == 2)
  }

  @Test func aLoadThatFailsKeepsWhatWasShown() async {
    let bench = TodayBench(.ofWork())
    await bench.show()
    let totals = bench.model.totals
    bench.loader.failure.value = SampleError("database is locked")
    await bench.passThePace(ofLoad: 1)
    await bench.loader.writes.again()
    await until { bench.model.failure != nil }
    #expect(bench.model.failure?.technical == "database is locked")
    #expect(totals != nil && bench.model.totals == totals)
    bench.loader.failure.value = nil
    await bench.passThePace(ofLoad: 2)
    await bench.loader.writes.again()
    await until { bench.model.failure == nil }
    #expect(bench.model.failure == nil)
  }
}
