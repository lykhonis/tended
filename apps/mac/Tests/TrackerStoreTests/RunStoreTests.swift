import Testing
import TrackerCore
import TrackerStore

@Suite struct RunStoreTests {
  private let file: TemporaryDatabase
  private let store: RunStore
  private let plain: PlainConnection

  init() throws {
    file = try TemporaryDatabase()
    store = RunStore(database: try file.open())
    plain = try PlainConnection(path: file.path)
  }

  @Test func aRunIsStartedKeptAliveAndStopped() throws {
    let id = try store.startRun(at: 1000)
    #expect(try rows() == [[id, "1000", "1000", nil]])
    try store.runAlive(id: id, at: 61_000)
    #expect(try rows() == [[id, "1000", "61000", nil]])
    try store.stopRun(id: id, at: 70_000)
    #expect(try rows() == [[id, "1000", "61000", "70000"]])
  }

  @Test func eachStartIsARunOfItsOwn() throws {
    let first = try store.startRun(at: 1000)
    let second = try store.startRun(at: 1000)
    try store.runAlive(id: second, at: 2000)
    try store.stopRun(id: second, at: 3000)
    #expect(first != second)
    #expect(Set(try rows()) == [[first, "1000", "1000", nil], [second, "1000", "2000", "3000"]])
  }

  @Test func theTimesOnlyMoveForward() throws {
    let id = try store.startRun(at: 1000)
    try store.runAlive(id: id, at: 5000)
    try store.runAlive(id: id, at: 4000)
    #expect(try rows() == [[id, "1000", "5000", nil]])
    try store.stopRun(id: id, at: 3000)
    #expect(try rows() == [[id, "1000", "5000", "5000"]])
    try store.stopRun(id: id, at: 6000)
    try store.stopRun(id: id, at: 5500)
    #expect(try rows() == [[id, "1000", "5000", "6000"]])
  }

  @Test func aStoppedRunIsNotMarkedAlive() throws {
    let id = try store.startRun(at: 1000)
    try store.stopRun(id: id, at: 5000)
    try store.runAlive(id: id, at: 6000)
    #expect(try rows() == [[id, "1000", "1000", "5000"]])
  }

  @Test func anUnknownRunIsAnError() throws {
    #expect(throws: RunStoreError.unknownRun(id: "missing")) { try store.runAlive(id: "missing", at: 1) }
    #expect(throws: RunStoreError.unknownRun(id: "missing")) { try store.stopRun(id: "missing", at: 1) }
    #expect(try rows().isEmpty)
  }

  private func rows() throws -> [[String?]] {
    try plain.rows("SELECT id, started_at, last_alive_at, stopped_at FROM tracker_run")
  }
}
