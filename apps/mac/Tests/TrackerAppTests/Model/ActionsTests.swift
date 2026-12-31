import Testing
import TrackerStore

@testable import TrackerApp
@testable import TrackerCore

@MainActor @Suite struct ActionsTests {
  private let today: StoredToday
  private let shown = FrontSession(sessionID: "ses-copy", title: "Site copy")

  init() throws { today = try StoredToday(.ofWork()) }

  private func stored() throws -> [Correction] { try CorrectionStore(database: today.database).corrections() }

  private func pins() throws -> [Observation] {
    try ObservationStore(database: today.database).observations(ObservationQuery(kinds: ["pin.started", "pin.ended"]))
  }

  @Test func eachFormOfACorrectionIsStoredAsItWasMade() async throws {
    let (range, now) = (TimeRange(start: 10, end: 20), today.now.value)
    let made = [
      today.actions.assignment(of: .session("ses-tools"), to: "client-a", projectID: "website"),
      today.actions.assignment(of: .time(range), to: "client-b"),
      today.actions.exclusion(of: .sessionDuring("ses-notes", range)),
    ]
    #expect(try stored().isEmpty)
    for correction in made { try await today.actions.store(correction) }
    let expected = [
      Correction(
        id: made[0].id, kind: .assign, sessionID: "ses-tools", startAt: nil, endAt: nil, clientID: "client-a",
        projectID: "website", createdAt: now, revertedAt: nil),
      Correction(
        id: made[1].id, kind: .assign, sessionID: nil, startAt: 10, endAt: 20, clientID: "client-b", projectID: nil,
        createdAt: now, revertedAt: nil),
      Correction(
        id: made[2].id, kind: .exclude, sessionID: "ses-notes", startAt: 10, endAt: 20, clientID: nil, projectID: nil,
        createdAt: now, revertedAt: nil),
    ]
    #expect(made == expected && Set(made.map(\.id)).count == 3)
    #expect(try stored() == expected.sorted { $0.id < $1.id })
  }

  @Test func aCorrectionThatCannotBeStoredThrows() async throws {
    let correction = today.actions.exclusion(of: .session("ses-tools"))
    try await today.actions.store(correction)
    await #expect(throws: (any Error).self) { try await today.actions.store(correction) }
    try await today.actions.revert(correction)
    await #expect(throws: CorrectionStoreError.alreadyReverted(id: correction.id)) {
      try await today.actions.revert(correction)
    }
  }

  @Test func pinningAndUnpinningAreObservationsOfTheOwner() async throws {
    let start = today.now.value
    try await today.actions.pin(Pin(clientID: "client-a", projectID: "website"))
    today.now.value = start + 1000
    try await today.actions.pin(Pin(clientID: "client-b", projectID: nil))
    today.now.value = start + 2000
    try await today.actions.unpin()
    let pins = try pins()
    #expect(
      pins.map(\.data) == [
        .pinStarted(clientID: "client-a", projectID: "website"), .pinStarted(clientID: "client-b", projectID: nil),
        .pinEnded,
      ])
    #expect(pins.map(\.at) == [start, start + 1000, start + 2000])
    #expect(pins.allSatisfy { $0.source == .manual && $0.sessionID == nil })
  }

  @Test func theSessionThatWasShownIsAssignedAlsoWhenAnotherIsInFrontSince() async throws {
    today.model.popoverOpened(at: InventedDay.at("09:30"))
    await today.show()
    #expect(today.model.inFront == .session(shown))
    today.model.popoverOpened(at: InventedDay.at("11:40"))
    await until { today.model.inFront != .loading }
    #expect(today.model.inFront != .session(shown))

    let other = today.actions.exclusion(of: .session("ses-tools"))
    try await today.actions.store(other)
    today.now.value += 1000
    let correction = today.actions.assignment(of: shown, to: "client-b")
    try await today.actions.store(correction)
    #expect(correction.sessionID == "ses-copy" && correction.startAt == nil && correction.endAt == nil)
    #expect(try stored() == [other, correction])

    today.now.value += 1000
    try await today.actions.revert(correction)
    #expect(try stored().map(\.revertedAt) == [nil, today.now.value])
  }

  @Test func anExcludedRangeTakesOutTheTimeOfTheOwnerAndUndoBringsItBack() async throws {
    await today.show()
    let before = try #require(today.model.totals)
    let range = TimeRange(start: InventedDay.at("09:00"), end: InventedDay.at("09:30"))
    let correction = today.actions.exclusion(of: .time(range))
    #expect(correction.kind == .exclude && correction.sessionID == nil && correction.clientID == nil)
    try await today.actions.store(correction)
    await until { today.model.totals != before }
    let half = try #require(today.model.totals?.first)
    #expect(before.first?.attentionHours == 1 && half.attentionHours == 0.5)
    #expect(before.first?.agentHours == 1 && half.agentHours == 1)

    try await today.actions.revert(correction)
    await until { today.model.totals == before }
    #expect(today.model.totals == before)
    #expect(try stored().map(\.id) == [correction.id])
  }
}
