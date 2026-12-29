import Foundation
import Testing
import TrackerCollect
import TrackerCore

@Suite struct PresenceChangeTests {
  private let bench: PresenceBench
  private let start = time("10:00:30")

  init() throws {
    bench = try PresenceBench()
  }

  @Test func sleepAndWakeAreWrittenInOrder() async throws {
    try await bench.run(
      .change(.systemSlept, at: time("10:00:40")), .change(.systemWoke, at: time("11:20:10")))
    let stored = try bench.observations(.systemSlept, .systemWoke)
    #expect(stored.map(\.data) == [.systemSlept, .systemWoke])
    #expect(stored.map(\.at) == [time("10:00:40"), time("11:20:10")])
  }

  @Test func lockAndUnlockAreWrittenInOrder() async throws {
    try await bench.run(
      .change(.screenLocked, at: time("10:00:40")), .change(.screenUnlocked, at: time("10:00:50")))
    let stored = try bench.observations(.screenLocked, .screenUnlocked)
    #expect(stored.map(\.data) == [.screenLocked, .screenUnlocked])
    #expect(stored.map(\.at) == [time("10:00:40"), time("10:00:50")])
  }

  @Test func theTimeZoneIsWrittenAtStartAndAtAChange() async throws {
    try await bench.run(
      from: start,
      .change(.timeZoneChanged(identifier: "Europe/Madrid"), at: time("10:00:40")),
      .change(.timeZoneChanged(identifier: "Asia/Tokyo"), at: time("10:00:50")))
    let stored = try bench.observations(.timezoneChanged)
    #expect(
      stored.map(\.data) == [
        .timezoneChanged(identifier: "Europe/Madrid"), .timezoneChanged(identifier: "Asia/Tokyo"),
      ])
    #expect(stored.map(\.at) == [start, time("10:00:50")])
  }

  @Test func everyChangeIsFromPresenceWithAnIdentifierOfItsOwn() async throws {
    try await bench.run(
      .change(.screenLocked, at: time("10:00:40")), .change(.screenUnlocked, at: time("10:00:41")),
      .change(.screenLocked, at: time("10:00:42")), .change(.systemSlept, at: time("10:00:43")))
    let stored = try bench.store.observations(ObservationQuery())
    #expect(stored.count == 5)
    #expect(Set(stored.map(\.id)).count == 5)
    #expect(stored.allSatisfy { UUID(uuidString: $0.id) != nil && $0.source == .presence && $0.sessionID == nil })
  }
}
