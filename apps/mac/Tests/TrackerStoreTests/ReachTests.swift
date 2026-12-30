import Foundation
import Testing
import TrackerCore
import TrackerStore

@Suite struct ReachTests {
  private let file: TemporaryDatabase
  private let database: TrackerDatabase

  init() throws {
    file = try TemporaryDatabase()
    database = try file.open()
  }

  private static func milliseconds(_ iso: String) -> Int64 {
    guard let date = try? Date(iso, strategy: .iso8601) else { preconditionFailure("not a time: \(iso)") }
    return Int64(date.timeIntervalSince1970) * 1000
  }

  private func seen(_ session: String, parent: String? = nil, at iso: String) -> Observation {
    let facts = SessionFacts(directory: "/work/a", parentID: parent, title: nil, createdAt: nil)
    return Observation(
      id: "seen-\(session)-\(iso)", source: .server, at: Self.milliseconds(iso), sessionID: session,
      data: .sessionSeen(facts))
  }

  private func prompt(_ session: String, at iso: String) -> Observation {
    Observation(
      id: "prompt-\(session)-\(iso)", source: .server, at: Self.milliseconds(iso), sessionID: session,
      data: .promptSent(messageID: "msg-\(iso)", automation: false))
  }

  /// The input that the loader gives for the day of `now` alone, with what is stored.
  private func reachOfDay(_ session: String, stored: [Observation]) throws -> TimeRange? {
    _ = try ObservationStore(database: database).insert(stored, receivedAt: 1)
    let day = TimeRange(
      start: Self.milliseconds("2026-01-05T00:00:00Z"), end: Self.milliseconds("2026-01-06T00:00:00Z"))
    let input = try CalculationLoader(database: database).calculationInput(
      range: day, now: Self.milliseconds("2026-01-05T12:00:00Z"), config: nil)
    return Calculation.reach(ofSession: session, in: input)
  }

  private var expected: TimeRange {
    TimeRange(start: Self.milliseconds("2026-01-02T00:00:00Z"), end: Self.milliseconds("2026-01-06T00:00:00Z"))
  }

  @Test func aSessionWithItsFirstObservationBeforeTheDayStartsTheReachOnThatFirstDay() throws {
    let reach = try reachOfDay(
      "ses-a",
      stored: [seen("ses-a", at: "2026-01-02T10:00:00Z"), prompt("ses-a", at: "2026-01-05T09:00:00Z")])
    #expect(reach == expected)
  }

  @Test func aSubagentWithItsTopLevelSessionsFirstObservationBeforeTheDayStartsTheReachOnThatFirstDay() throws {
    let reach = try reachOfDay(
      "ses-sub",
      stored: [
        seen("ses-top", at: "2026-01-02T10:00:00Z"),
        seen("ses-sub", parent: "ses-top", at: "2026-01-05T09:00:00Z"),
      ])
    #expect(reach == expected)
  }
}
