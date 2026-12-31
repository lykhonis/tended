import Testing
import TrackerCore
import TrackerStore

@testable import TrackerApp

@MainActor @Suite struct ActionsKnownTests {
  private let today: StoredToday

  init() throws { today = try StoredToday(.ofWork()) }

  private func stored() throws -> [Correction] { try CorrectionStore(database: today.database).corrections() }

  private func shownInput() async throws -> CalculationInput {
    await today.show()
    today.model.disappeared()
    return try #require(today.model.input)
  }

  @Test func theValueThatWasMadeIsStoredAfterTheInputItWasShownFor() async throws {
    let input = try await shownInput()
    let correction = today.actions.assignment(of: .session("ses-tools"), to: "client-b")
    #expect(try await today.actions.store(correction, shownFor: input) == .added)
    #expect(try stored() == [correction])
  }

  @Test func afterAnotherCorrectionNothingIsStored() async throws {
    let input = try await shownInput()
    let correction = today.actions.assignment(of: .session("ses-tools"), to: "client-b")
    let other = today.actions.exclusion(of: .session("ses-notes"))
    try await today.actions.store(other)
    #expect(try await today.actions.store(correction, shownFor: input) == .correctionsChanged)
    #expect(try stored() == [other])
  }

  @Test func afterAnotherVersionOfTheConfigurationNothingIsStored() async throws {
    let input = try await shownInput()
    let correction = today.actions.assignment(of: .session("ses-tools"), to: "client-b")
    try InventedDay.store([InventedDay.clientA], in: today.database)
    #expect(try await today.actions.store(correction, shownFor: input) == .configChanged)
    #expect(try stored().isEmpty)
  }

  @Test func aRevertRepeatedAfterItWasDoneKeepsItsMoment() async throws {
    let correction = today.actions.exclusion(of: .session("ses-tools"))
    try await today.actions.store(correction)
    let moment = today.now.value
    try await today.actions.revert(correction)
    today.now.value += 1000
    try await today.actions.revert(correction)
    #expect(try stored().map(\.revertedAt) == [moment])
  }

  @Test func aRevertOfAnUnknownCorrectionThrows() async throws {
    let correction = today.actions.exclusion(of: .session("ses-tools"))
    await #expect(throws: CorrectionStoreError.unknownCorrection(id: correction.id)) {
      try await today.actions.revert(correction)
    }
  }
}
