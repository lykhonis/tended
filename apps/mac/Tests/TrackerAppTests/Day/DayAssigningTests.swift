import Testing
import TrackerCore
import TrackerStore

@testable import TrackerApp

@MainActor @Suite struct DayAssigningTests {
  enum Way: CaseIterable { case drag, menu, keyboard }

  private func assign(_ way: Way, _ bench: DayBench) async throws -> AssignTarget {
    let target = try #require(bench.model.target("client-b"))
    let tools = DayRow(owner: .place(.folder("/play/tools")), sessionID: "ses-tools")
    switch way {
    case .drag: #expect(bench.model.drop(["ses-tools"], on: target))
    case .menu: await bench.model.assign(.session("ses-tools"), to: target)
    case .keyboard:
      while bench.model.selection?.row != tools { #expect(bench.model.press(.down)) }
      for key in [DayKey.choose, .down, .choose] { #expect(bench.model.press(key)) }
    }
    return target
  }

  @Test(arguments: Way.allCases) func eachWayAsksForTheEffectAndStoresNothing(way: Way) async throws {
    let bench = DayBench()
    await bench.show()
    let target = try await assign(way, bench)
    await until { bench.model.effect.state.effect != nil }
    let asked = try #require(bench.model.effect.state.asked)
    #expect(asked.sessionTitle == "Tidy up" && asked.correction.kind == .assign)
    #expect(asked.correction.sessionID == "ses-tools" && asked.correction.clientID == "client-b")
    #expect(asked.correction.startAt == nil && asked.correction.endAt == nil)
    #expect(bench.model.shownPlace == target)
    #expect(bench.corrections.calls.value.isEmpty)
    #expect(bench.loader.calls.value.count == 2 && bench.loader.calls.value.allSatisfy { !$0.isOnMainThread })
  }

  @Test func theEffectIsAskedInTheInputOfTheDayThatShows() async throws {
    let bench = DayBench()
    await bench.show()
    bench.now.value += 60_000
    _ = try await assign(.drag, bench)
    await until { bench.model.effect.state.effect != nil }
    #expect(bench.loader.calls.value.map(\.now) == [InventedDay.at("12:00"), InventedDay.at("12:00")])
  }

  @Test func cancelStoresNothingAndTakesTheEffectAway() async throws {
    let bench = DayBench()
    await bench.show()
    _ = try await assign(.drag, bench)
    await until { bench.model.effect.state.effect != nil }
    bench.model.cancelAssignment()
    #expect(bench.model.effect.state == .idle && bench.model.shownPlace == nil)
    #expect(bench.corrections.calls.value.isEmpty)
  }

  @Test func assignStoresExactlyTheCorrectionThatWasShownAndUndoTakesItBack() async throws {
    let day = try StoredDay()
    await day.show()
    let before = day.model.content
    let target = try #require(day.model.target("client-b"))
    await day.model.assign(.session("ses-tools"), to: target)
    await until { day.model.effect.state.effect != nil }
    let shown = try #require(day.model.effect.state.asked).correction
    await day.model.assignShown()
    #expect(try day.stored() == [shown] && day.model.shownPlace == target)
    await until { day.model.client("client-b")?.sessions.map(\.id) == ["ses-tools"] }
    #expect(day.model.client("client-b")?.own.isEmpty == false)
    await day.model.undo()
    #expect(try day.stored().map(\.id) == [shown.id] && day.stored().first?.revertedAt != nil)
    await until { day.model.content == before }
    #expect(day.model.content == before && day.model.shownPlace == nil && !day.model.canUndo)
  }

  @Test func whileAWriteIsUnderWayASecondDropAsksNothing() async throws {
    let bench = DayBench()
    await bench.show()
    let target = try await assign(.drag, bench)
    await until { bench.model.effect.state.effect != nil }
    bench.corrections.isHeld.value = true
    let storing = Task.immediate { await bench.model.assignShown() }
    try await expectNothingIsAsked(bench, target)
    bench.corrections.isHeld.value = false
    await storing.value
    bench.corrections.isHeld.value = true
    let reverting = Task.immediate { await bench.model.undo() }
    try await expectNothingIsAsked(bench, target)
    bench.corrections.isHeld.value = false
    await reverting.value
    #expect(bench.model.effect.state == .idle && bench.corrections.calls.value.count == 2)
  }

  private func expectNothingIsAsked(_ bench: DayBench, _ place: AssignTarget) async throws {
    let state = bench.model.effect.state
    let other = try #require(bench.model.target("client-a"))
    #expect(!bench.model.drop(["ses-notes"], on: other))
    await bench.model.assign(.session("ses-notes"), to: other)
    #expect(bench.model.effect.state == state && bench.model.shownPlace == place)
  }

  @Test func anotherDayTakesAnEffectAwayAndLeavesAWriteToEnd() async throws {
    let bench = DayBench()
    await bench.show()
    _ = try await assign(.drag, bench)
    await until { bench.model.effect.state.effect != nil }
    bench.model.show("2026-01-14")
    #expect(bench.model.effect.state == .idle && bench.model.shownPlace == nil)
    bench.model.show(InventedDay.day)
    await until { bench.model.content != nil }
    _ = try await assign(.drag, bench)
    await until { bench.model.effect.state.effect != nil }
    bench.corrections.isHeld.value = true
    let storing = Task.immediate { await bench.model.assignShown() }
    bench.model.show("2026-01-14")
    bench.corrections.isHeld.value = false
    await storing.value
    #expect(bench.model.effect.state == .idle && bench.model.shownPlace == nil)
    #expect(bench.corrections.stored.value.count == 1 && bench.model.ruleOffer.rule == nil)
  }

  @Test func aStoreThatFailsAfterTheDayWasLeftIsStillSeen() async throws {
    let bench = DayBench()
    await bench.show()
    let target = try await assign(.drag, bench)
    await until { bench.model.effect.state.effect != nil }
    bench.corrections.isHeld.value = true
    bench.corrections.failure.value = .inPlaceOfTheWrite
    let storing = Task.immediate { await bench.model.assignShown() }
    bench.model.show("2026-01-14")
    #expect(bench.model.shownPlace == nil)
    bench.corrections.isHeld.value = false
    await storing.value
    #expect(bench.model.effect.failure != nil && bench.model.shownPlace == target)
  }

  @Test func anEffectPutAsideKeepsItsUndoAndOneThatIsNotStoredGoes() async throws {
    let bench = DayBench()
    await bench.show()
    let target = try await assign(.drag, bench)
    await until { bench.model.effect.state.effect != nil }
    bench.model.putAside(try #require(bench.model.target("client-a")))
    #expect(bench.model.shownPlace == target)
    await bench.model.assignShown()
    bench.model.putAside(target)
    #expect(bench.model.shownPlace == nil && bench.model.canUndo && bench.model.ruleOffer.rule == nil)
    await bench.model.undo()
    #expect(!bench.model.canUndo && bench.corrections.stored.value.first?.revertedAt != nil)
    _ = try await assign(.drag, bench)
    bench.model.putAside(target)
    #expect(bench.model.effect.state == .idle && bench.model.shownPlace == nil)
  }

  @Test func theLinesOfAllDaysOfTheSessionShowFromTheViewOfTheSecond() async throws {
    let day = try StoredDay(.ofTwoDays(), now: InventedDay.at("36:00"))
    try SnapshotStore(database: day.database).saveSnapshot(
      ReportSnapshot(of: "client-b", from: "2026-01-01", to: "2026-01-15"))
    await day.show()
    #expect(day.model.day == "2026-01-16")
    let target = try #require(day.model.target("client-b"))
    await day.model.assign(.session("ses-tools"), to: target)
    await until { day.model.effect.state.effect != nil }
    let lines = try #require(day.model.effect.state.effect).lines
    #expect(lines.map(\.difference.day) == ["2026-01-15", "2026-01-16"])
    #expect(lines.map(\.isInSavedReport) == [true, false])
  }

  @Test func aSessionOfTwoDaysTakesOneLoadBesideThatOfTheDay() async throws {
    let bench = DayBench(.ofTwoDays())
    bench.now.value = InventedDay.at("36:00")
    bench.model.show("2026-01-16")
    await bench.show()
    let loads = bench.loader.calls.value.count
    _ = try await assign(.drag, bench)
    await until { bench.model.effect.state.effect != nil }
    #expect(bench.model.effect.state.effect?.lines.count == 2)
    #expect(bench.loader.calls.value.count == loads + 1)
  }

  @Test func onlyASessionOfTheDayCanBeDropped() async throws {
    let bench = DayBench()
    await bench.show()
    let target = try #require(bench.model.target("client-b"))
    #expect(!bench.model.drop(["some text"], on: target) && !bench.model.drop([], on: target))
    #expect(bench.model.effect.state == .idle)
  }

  @Test(arguments: [true, false]) func withoutAnActiveClientNothingAssigns(hasArchived: Bool) async throws {
    var day = InventedDay.ofWork()
    day.clients = hasArchived ? [InventedDay.clientA.replacing(archived: true)] : []
    let bench = DayBench(day)
    await bench.show()
    let archived = AssignTarget(clientID: "client-a", projectID: nil, client: "client-a", project: nil)
    #expect(!bench.model.canAssign && !bench.model.drop(["ses-tools"], on: archived))
    await bench.model.assign(.session("ses-tools"), to: archived)
    #expect(bench.model.press(.down) && bench.model.press(.right))
    #expect(!bench.model.press(.choose) && bench.model.choice == nil)
    #expect(bench.model.effect.state == .idle && bench.corrections.calls.value.isEmpty)
    #expect(bench.model.canExclude)
    await bench.model.exclude()
    #expect(bench.corrections.stored.value.map(\.kind) == [.exclude])
    #expect(bench.model.ruleOffer.rule == nil)
  }
}
