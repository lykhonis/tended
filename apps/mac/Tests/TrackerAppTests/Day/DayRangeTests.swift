import Testing
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct DayRangeTests {
  private static let half = TimeRange(start: InventedDay.at("09:00"), end: InventedDay.at("09:30"))
  private static let later = TimeRange(start: InventedDay.at("09:30"), end: InventedDay.at("09:45"))
  private static let ofA = DayRow(owner: .client("client-a"))
  private static let copy = DayRow(owner: .client("client-a"), sessionID: "ses-copy")

  @Test func assigningARangeOfTheTimelineStoresTheRangeAndTheClient() async throws {
    let day = try StoredDay()
    await day.show()
    day.model.select(Self.half, on: Self.ofA)
    await day.model.assignSelection(to: try #require(day.model.target("client-b")))
    let stored = try #require(try day.stored().first)
    #expect(try day.stored().count == 1 && stored.kind == .assign && stored.sessionID == nil)
    #expect(stored.startAt == Self.half.start && stored.endAt == Self.half.end && stored.clientID == "client-b")
    #expect(day.model.effect.state == .idle && day.model.canUndo && day.model.selection?.range == nil)
    await until { day.model.client("client-b")?.own.united() == [Self.half] }
    #expect(day.model.client("client-b")?.own.united() == [Self.half])
    await day.model.undo()
    #expect(try day.stored().first?.revertedAt != nil && !day.model.canUndo)
    await until { day.model.client("client-b")?.own == [] }
    #expect(day.model.client("client-a")?.own.united() == [InventedDay.wholeMorning])
  }

  @Test func assigningARangeOnTheLaneOfASessionStoresBoth() async throws {
    let bench = DayBench()
    await bench.show()
    bench.model.select(Self.half, on: Self.copy)
    #expect(!bench.model.canExclude)
    await bench.model.assignSelection(to: try #require(bench.model.target("client-b")))
    let stored = try #require(bench.corrections.stored.value.first)
    #expect(stored.sessionID == "ses-copy" && stored.startAt == Self.half.start && stored.endAt == Self.half.end)
    #expect(stored.kind == .assign && stored.clientID == "client-b" && bench.corrections.callsOnMainThread.value == 0)
    #expect(bench.model.effect.state == .idle && bench.model.ruleOffer.rule == nil)
  }

  @Test func excludingARangeTakesTheTimeOfTheOwnerAndLeavesTheAgents() async throws {
    var invented = InventedDay.ofWork()
    invented.agent("ses-agent", from: "09:10", until: "09:50")
    let day = try StoredDay(invented)
    await day.show()
    let before = try #require(day.model.content)
    day.model.select(Self.half, on: Self.ofA)
    #expect(day.model.canExclude)
    await day.model.exclude()
    let stored = try #require(try day.stored().first)
    #expect(stored.kind == .exclude && stored.sessionID == nil && stored.clientID == nil && stored.projectID == nil)
    #expect(stored.startAt == Self.half.start && stored.endAt == Self.half.end)
    await until { day.model.content != before }
    let after = try #require(day.model.content)
    let groups = after.clients + after.places
    #expect(groups.flatMap(\.own).allSatisfy { $0.end <= Self.half.start || $0.start >= Self.half.end })
    #expect(after.clients.map(\.agents) == before.clients.map(\.agents))
    #expect(after.places.map(\.agents) == before.places.map(\.agents))
    await day.model.undo()
    await until { day.model.content == before }
    #expect(day.model.content == before)
  }

  @Test func aWriteThatFailsShowsAndKeepsTheSelection() async {
    let bench = DayBench()
    await bench.show()
    bench.corrections.failure.value = .inPlaceOfTheWrite
    bench.model.select(Self.half, on: Self.ofA)
    await bench.model.exclude()
    #expect(
      bench.model.changeFailure
        == Explanation(text: "The change could not be stored.", technical: "database is locked"))
    #expect(bench.model.selection?.range == Self.half && !bench.model.canUndo)
    bench.corrections.failure.value = nil
    await bench.model.exclude()
    #expect(bench.model.changeFailure == nil && bench.model.canUndo)
    bench.corrections.failure.value = .inPlaceOfTheWrite
    await bench.model.undo()
    #expect(bench.model.changeFailure?.text == "The change could not be undone." && bench.model.canUndo)
  }

  @Test func aSecondPressWhileAWriteIsUnderWayStoresNothing() async {
    let bench = DayBench()
    await bench.show()
    bench.model.select(Self.half, on: Self.ofA)
    bench.corrections.isHeld.value = true
    let storing = Task.immediate { await bench.model.exclude() }
    await bench.model.exclude()
    bench.corrections.isHeld.value = false
    await storing.value
    #expect(bench.corrections.calls.value.count == 1)
  }

  @Test func anotherDayTakesTheSelectionAndTheUndoAway() async {
    let bench = DayBench()
    await bench.show()
    bench.model.select(Self.half, on: Self.ofA)
    await bench.model.exclude()
    bench.model.select(Self.half, on: Self.ofA)
    bench.model.show("2026-01-14")
    #expect(bench.model.selection == nil && !bench.model.canUndo)
  }

  @Test func theUndoOfASessionAndThatOfARangeLiveSideBySideTheNewerFirst() async throws {
    let day = try StoredDay()
    await day.show()
    let target = try #require(day.model.target("client-b"))
    let kinds = { day.model.undosNewestFirst.map { if case .session = $0 { "session" } else { "range" } } }
    day.model.select(Self.half, on: Self.ofA)
    await day.model.exclude()
    day.now.value += 1
    await day.model.assign(.session("ses-tools"), to: target)
    #expect(kinds() == ["range"])
    await until { day.model.effect.state.effect != nil }
    await day.model.assignShown()
    #expect(kinds() == ["session", "range"])
    day.now.value += 1
    day.model.select(Self.later, on: Self.ofA)
    await day.model.exclude()
    #expect(kinds() == ["range", "session"] && day.model.shownPlace == target)
    await day.model.undo()
    #expect(kinds() == ["session"])
    #expect(try day.stored().map { $0.revertedAt != nil } == [false, false, true])
    await day.model.undo()
    #expect(kinds().isEmpty)
    #expect(try day.stored().map { $0.revertedAt != nil } == [false, true, true])
  }

  @Test func eitherUndoTakesBackWhatItNames() async throws {
    let bench = DayBench()
    await bench.show()
    await bench.model.untilAssigned("ses-tools", to: try #require(bench.model.target("client-b")))
    bench.model.select(Self.half, on: Self.ofA)
    await bench.model.exclude()
    let older = try #require(bench.model.undosNewestFirst.last)
    await bench.model.undo(older)
    #expect(bench.corrections.stored.value.map { $0.revertedAt != nil } == [true, false])
    #expect(
      bench.model.undosNewestFirst.count == 1 && bench.model.effect.state == .idle && bench.model.ruleOffer.rule == nil)
    await bench.model.undo(older)
    #expect(bench.corrections.stored.value.map { $0.revertedAt != nil } == [true, false])
  }

  @Test func anotherAssignmentTakesTheUndoOfTheSessionAndLeavesThatOfTheRange() async throws {
    let bench = DayBench()
    await bench.show()
    let target = try #require(bench.model.target("client-b"))
    await bench.model.untilAssigned("ses-tools", to: target)
    bench.model.select(Self.half, on: Self.ofA)
    await bench.model.exclude()
    #expect(bench.model.drop(["ses-notes"], on: target))
    #expect(bench.model.undosNewestFirst.count == 1)
    bench.model.cancelAssignment()
    #expect(bench.model.undosNewestFirst.count == 1 && bench.model.canUndo)
  }

  @Test func aFailedRangeWriteLeavesTheUndoOfTheSession() async throws {
    let bench = DayBench()
    await bench.show()
    await bench.model.untilAssigned("ses-tools", to: try #require(bench.model.target("client-b")))
    bench.model.select(Self.half, on: Self.ofA)
    bench.corrections.failure.value = .inPlaceOfTheWrite
    await bench.model.exclude()
    #expect(bench.model.canUndo && bench.model.effect.state != .idle)
  }

  @Test func aFailedRangeWriteLeavesTheUndoOfTheRangeBefore() async throws {
    let bench = DayBench()
    await bench.show()
    bench.model.select(Self.half, on: Self.ofA)
    await bench.model.exclude()
    bench.model.select(Self.later, on: Self.ofA)
    bench.corrections.failure.value = .inPlaceOfTheWrite
    await bench.model.exclude()
    #expect(bench.model.canUndo)
  }

  @Test func aRangeSelectedDuringAWriteStaysSelected() async {
    let bench = DayBench()
    await bench.show()
    bench.model.select(Self.half, on: Self.ofA)
    bench.corrections.isHeld.value = true
    let storing = Task.immediate { await bench.model.exclude() }
    bench.model.select(Self.later, on: Self.ofA)
    bench.corrections.isHeld.value = false
    await storing.value
    #expect(bench.model.selection?.range == Self.later)
  }

  @Test func aRangeOfAnotherDayIsNotStored() async throws {
    let bench = DayBench()
    await bench.show()
    let before = TimeRange(start: Self.half.start - 86_400_000, end: Self.half.end - 86_400_000)
    await bench.model.assign(.time(before), to: try #require(bench.model.target("client-b")))
    #expect(bench.corrections.calls.value.isEmpty)
  }
}
