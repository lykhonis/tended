import SwiftUI
import Testing
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct DayKeyboardTests {
  private func shown() async -> DayBench {
    let bench = DayBench()
    await bench.show()
    return bench
  }

  private func press(_ keys: DayKey..., on bench: DayBench) {
    for key in keys { #expect(bench.model.press(key)) }
  }

  @Test func upAndDownGoThroughTheRowsAndStopAtTheEnds() async throws {
    let bench = await shown()
    let rows = try #require(bench.model.content).rows
    press(.down, on: bench)
    #expect(bench.model.selection == DaySelection(row: rows[0], range: nil))
    press(.up, .down, .down, on: bench)
    #expect(bench.model.selection?.row == rows[2])
    for _ in rows { press(.down, on: bench) }
    #expect(bench.model.selection?.row == rows.last)
  }

  @Test func leftAndRightSelectTheFirstTimeOfTheRowThenMoveIt() async {
    let bench = await shown()
    press(.down, .right, on: bench)
    #expect(bench.model.selection?.range == InventedDay.wholeMorning)
    press(.right, on: bench)
    let step = DayModel.step
    #expect(
      bench.model.selection?.range
        == TimeRange(start: InventedDay.at("09:00") + step, end: InventedDay.at("10:00") + step))
    press(.left, .left, on: bench)
    #expect(bench.model.selection?.range?.start == InventedDay.at("09:00") - step)
  }

  @Test func withShiftTheEndMovesAndTheRangeNeverEndsBeforeItStarts() async {
    let bench = await shown()
    press(.down, .right, .extendRight, on: bench)
    #expect(bench.model.selection?.range?.end == InventedDay.at("10:00") + DayModel.step)
    for _ in 0..<20 { press(.extendLeft, on: bench) }
    #expect(
      bench.model.selection?.range
        == TimeRange(start: InventedDay.at("09:00"), end: InventedDay.at("09:00") + DayModel.step))
  }

  @Test func aRangeStaysInItsDay() async {
    let bench = await shown()
    let last = TimeRange(start: InventedDay.range.end - DayModel.step, end: InventedDay.range.end)
    bench.model.select(last, on: DayRow(owner: .client("client-a")))
    press(.right, .extendRight, on: bench)
    #expect(bench.model.selection?.range == last)
  }

  @Test func theKeyboardExcludesAndAssignsARangeAndUndoes() async {
    let bench = await shown()
    press(.down, .right, .exclude, on: bench)
    await until { bench.model.canUndo }
    #expect(bench.corrections.stored.value.map(\.kind) == [.exclude])
    await bench.model.undo()
    press(.right, on: bench)
    #expect(bench.corrections.stored.value.first?.revertedAt != nil)
    press(.choose, .down, .choose, on: bench)
    await until { bench.model.canUndo }
    #expect(bench.corrections.stored.value.last?.clientID == "client-b")
    #expect(bench.corrections.stored.value.last?.startAt == InventedDay.at("09:00"))
  }

  @Test func theKeyboardAssignsARangeOfASession() async {
    let bench = await shown()
    press(.down, .down, .right, .choose, .choose, on: bench)
    await until { bench.model.canUndo }
    #expect(bench.corrections.stored.value.map(\.sessionID) == ["ses-copy"])
    #expect(bench.corrections.stored.value.first?.startAt == InventedDay.at("09:00"))
  }

  @Test func theChoiceStaysInTheListAndEscapeClosesItThenTheSelection() async {
    let bench = await shown()
    press(.down, .down, .choose, .up, on: bench)
    #expect(bench.model.choice?.clientID == "client-a")
    press(.down, .down, .down, on: bench)
    #expect(bench.model.choice?.clientID == "client-b")
    press(.escape, on: bench)
    #expect(bench.model.choice == nil && bench.model.selection != nil)
    press(.escape, on: bench)
    #expect(bench.model.selection == nil && !bench.model.press(.escape))
  }

  @Test func aLaneWithoutARangeOffersNothing() async {
    let bench = await shown()
    press(.down, on: bench)
    #expect(!bench.model.press(.choose) && !bench.model.press(.exclude))
  }

  @Test func theKeysOfTheKeyboardAreThoseOfTheDay() {
    #expect(DayKey(.upArrow, []) == .up && DayKey(.downArrow, []) == .down)
    #expect(DayKey(.leftArrow, []) == .left && DayKey(.leftArrow, .shift) == .extendLeft)
    #expect(DayKey(.rightArrow, .numericPad) == .right && DayKey(.rightArrow, .shift) == .extendRight)
    #expect(DayKey(.return, []) == .choose && DayKey(.escape, []) == .escape)
    #expect(DayKey(.delete, []) == .exclude && DayKey(.deleteForward, []) == .exclude)
    #expect(DayKey(.delete, .command) == nil && DayKey(.leftArrow, .option) == nil && DayKey("a", []) == nil)
  }

  @Test func whileNothingIsLoadedNoKeyDoesAnything() {
    let bench = DayBench()
    for key in DayKey.allCases { #expect(!bench.model.press(key)) }
  }

  @Test func theChoiceStaysOnItsClientWhenTheListChanges() async {
    let bench = DayBench()
    await bench.show()
    bench.model.select(InventedDay.wholeMorning, on: DayRow(owner: .client("client-a")))
    #expect(bench.model.press(.choose))
    var day = InventedDay.ofWork()
    day.clients = [InventedDay.clientB, InventedDay.clientA]
    bench.loader.day.value = day
    await bench.loader.writes.again()
    #expect(bench.model.content?.targets.first?.clientID == "client-b")
    _ = bench.model.press(.choose)
    await until { bench.model.canUndo }
    #expect(bench.corrections.stored.value.map(\.clientID) == ["client-a"])
  }
}
