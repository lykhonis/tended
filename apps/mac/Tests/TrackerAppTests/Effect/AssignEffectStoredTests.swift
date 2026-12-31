import Testing
import TrackerCore
import TrackerStore

@testable import TrackerApp

@MainActor @Suite struct AssignEffectStoredTests {
  private let today: StoredToday
  private let effect: AssignEffect

  init() throws {
    var day = InventedDay.ofWork()
    day.clients = [InventedDay.clientA]
    today = try StoredToday(day)
    try InventedDay.store([InventedDay.clientA, InventedDay.clientB], in: today.database)
    effect = AssignEffect(
      calculation: CalculationLoader(database: today.database), snapshots: SnapshotStore(database: today.database),
      actions: today.actions)
  }

  private func stored() throws -> [Correction] { try CorrectionStore(database: today.database).corrections() }

  private func untilReady() async throws -> (asked: AssignEffect.Asked, effect: AssignEffect.Effect) {
    await today.show()
    today.model.disappeared()
    let correction = today.actions.assignment(of: .session("ses-tools"), to: "client-b")
    effect.ask(correction, sessionTitle: "Tidy up", in: try #require(today.model.input))
    await until { effect.state.effect != nil }
    return (.init(correction: correction, sessionTitle: "Tidy up"), try #require(effect.state.effect))
  }

  private func resultOfTheReach() throws -> CalculationResult {
    let input = try #require(today.model.input)
    let reach = try #require(Calculation.reach(ofSession: "ses-tools", in: input))
    return try result(over: reach)
  }

  private func result(over range: TimeRange) throws -> CalculationResult {
    Calculation.run(
      try CalculationLoader(database: today.database).calculationInput(
        range: range, now: today.now.value, config: nil))
  }

  @Test func theEffectThatWasShownIsTheChangeThatIsMade() async throws {
    let (asked, shown) = try await untilReady()
    let before = try resultOfTheReach()
    await effect.assign()
    let after = try resultOfTheReach()
    #expect(try effect.state == .assigned(asked) && stored() == [asked.correction])
    let differences = Billing.differences(before: before.lines, after: after.lines)
    #expect(!differences.isEmpty && shown.lines.map(\.difference) == differences)
    #expect(UnassignedTime.total(before.unassigned) == shown.unassignedBefore)
    #expect(UnassignedTime.total(after.unassigned) == shown.unassignedAfter)

    await effect.undo()
    #expect(effect.state == .idle)
    #expect(Billing.differences(before: before.lines, after: try resultOfTheReach().lines).isEmpty)
  }

  @Test func anImportOfAnEarlierDayAfterTheInputShowsInTheEffect() async throws {
    await today.show()
    today.model.disappeared()
    let input = try #require(today.model.input)
    var imported = InventedDay()
    imported.agent("ses-tools", from: "00:00", until: "01:00")
    let day: Int64 = 86_400_000
    let observations = imported.observations.filter { $0.sessionID != nil }.map {
      Observation(
        id: "imported-\($0.id)", source: $0.source, at: $0.at - day, sessionID: $0.sessionID, data: $0.data)
    }
    _ = try ObservationStore(database: today.database).insert(observations, receivedAt: 2)

    effect.ask(today.actions.assignment(of: .session("ses-tools"), to: "client-b"), sessionTitle: nil, in: input)
    await until { effect.state.effect != nil }
    let shown = try #require(effect.state.effect)
    let range = TimeRange(start: InventedDay.range.start - day, end: InventedDay.range.end)
    let before = try result(over: range)
    await effect.assign()
    let differences = Billing.differences(before: before.lines, after: try result(over: range).lines)
    #expect(differences.map(\.day) == ["2026-01-14", "2026-01-15"])
    #expect(shown.lines.map(\.difference) == differences)
  }

  @Test func aCorrectionStoredBeforeThePressRefusesIt() async throws {
    let (asked, _) = try await untilReady()
    let other = today.actions.exclusion(of: .session("ses-notes"))
    try await today.actions.store(other)
    await effect.assign()
    #expect(try effect.state == .refused(asked, .correctionsChanged) && stored() == [other])
  }

  @Test func anUndoOfTheVersionThatAddedTheClientRefusesThePress() async throws {
    let (asked, _) = try await untilReady()
    let config = ConfigStore(database: today.database)
    #expect(try config.appendConfigUndo(versions: [2], at: 1, unlessBlocked: { $0.clientIDs.sorted() }) == .stored)
    await effect.assign()
    #expect(try effect.state == .refused(asked, .configChanged) && stored().isEmpty)
  }
}
