import Foundation
import Testing
import TrackerCore

@testable import TrackerApp

private struct ThreadRecord: CorrectionStoring, ObservationStoring {
  let isOnMainThread = SharedValue<[String: Bool]>([:])

  private func note(_ call: String) { isOnMainThread.update { $0[call] = Thread.isMainThread } }

  func add(_ correction: Correction) throws { note("add") }
  func revert(correctionID: String, at: Int64) throws { note("revert") }
  func corrections() throws -> [Correction] { [] }

  func insert(_ observations: [Observation], receivedAt: Int64) throws -> Int {
    note("insert")
    return observations.count
  }
  func store(_ batch: SpoolBatch) throws -> Int { 0 }
  func observations(_ query: ObservationQuery) throws -> [Observation] { [] }
  func spoolPosition(file: String) throws -> Int64? { nil }
  func spoolFiles() throws -> Set<String> { [] }
  func forgetSpoolFile(_ file: String) throws {}
  func ingestHealth() throws -> IngestHealth { .sample() }
}

@MainActor @Suite struct ActionsThreadTests {
  private let record = ThreadRecord()
  private var actions: Actions { Actions(corrections: record, observations: record, now: { 1000 }) }

  @Test func aCorrectionIsNotStoredOnTheMainThread() async throws {
    try await actions.store(actions.exclusion(of: .session("ses-a")))
    #expect(record.isOnMainThread.value == ["add": false])
  }

  @Test func aCorrectionIsNotRevertedOnTheMainThread() async throws {
    try await actions.revert(actions.exclusion(of: .session("ses-a")))
    #expect(record.isOnMainThread.value == ["revert": false])
  }

  @Test func aPinIsNotStoredOnTheMainThread() async throws {
    try await actions.pin(Pin(clientID: "client-a", projectID: nil))
    #expect(record.isOnMainThread.value == ["insert": false])
  }
}
