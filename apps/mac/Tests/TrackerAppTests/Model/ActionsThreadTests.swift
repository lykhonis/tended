import Foundation
import Testing
import TrackerCore

@testable import TrackerApp

private struct ThreadRecord: CorrectionStoring, ObservationStoring {
  let isOnMainThread = SharedValue<[String: Bool]>([:])
  let storedBefore: Correction?

  private func note(_ call: String) { isOnMainThread.update { $0[call] = Thread.isMainThread } }

  func add(_ correction: Correction) throws { note("add") }
  func add(
    _ correction: Correction, ifStoredAre known: [Correction], under config: ConfigHistory
  ) throws -> CorrectionAddResult {
    note("add beside the known")
    if storedBefore != nil { throw SampleError("the answer was lost") }
    return .added
  }
  func revert(correctionID: String, at: Int64) throws {
    note("revert")
    if storedBefore != nil { throw SampleError("already reverted") }
  }
  func corrections() throws -> [Correction] {
    note("corrections")
    return [storedBefore].compactMap(\.self)
  }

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
  private static let reverted = Correction(
    id: "cor-1", kind: .exclude, sessionID: "ses-a", startAt: nil, endAt: nil, clientID: nil, projectID: nil,
    createdAt: 1, revertedAt: 2)

  private let record = ThreadRecord(storedBefore: nil)
  private var actions: Actions { Actions(corrections: record, observations: record, now: { 1000 }) }

  @Test func aCorrectionIsNotStoredOnTheMainThread() async throws {
    try await actions.store(actions.exclusion(of: .session("ses-a")))
    #expect(record.isOnMainThread.value == ["add": false])
  }

  @Test func aCorrectionIsNotStoredBesideTheKnownOnTheMainThread() async throws {
    let correction = actions.assignment(of: .session("ses-a"), to: "client-a")
    #expect(try await actions.store(correction, shownFor: InventedDay().input()) == .added)
    #expect(record.isOnMainThread.value == ["add beside the known": false])
  }

  @Test func theCorrectionsAreNotReadOnTheMainThreadAfterAStoreThatThrew() async throws {
    let correction = actions.assignment(of: .session("ses-a"), to: "client-a")
    let record = ThreadRecord(storedBefore: correction)
    let actions = Actions(corrections: record, observations: record, now: { 1000 })
    #expect(try await actions.store(correction, shownFor: InventedDay().input()) == .added)
    #expect(record.isOnMainThread.value == ["add beside the known": false, "corrections": false])
  }

  @Test func theCorrectionsAreNotReadOnTheMainThreadAfterARevertThatThrew() async throws {
    let record = ThreadRecord(storedBefore: Self.reverted)
    try await Actions(corrections: record, observations: record, now: { 1000 }).revert(Self.reverted)
    #expect(record.isOnMainThread.value == ["revert": false, "corrections": false])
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
