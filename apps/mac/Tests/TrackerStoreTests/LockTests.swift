import Testing
import TrackerCore
import TrackerStore

@Suite struct LockTests {
  private let file: TemporaryDatabase
  private let store: ObservationStore
  private let plain: PlainConnection

  init() throws {
    file = try TemporaryDatabase()
    store = ObservationStore(database: try file.open())
    plain = try PlainConnection(path: file.path)
  }

  @Test(arguments: ["BEGIN IMMEDIATE", "BEGIN EXCLUSIVE"])
  func aWriteWaitsForTheLockOfAnotherConnection(lock: String) async throws {
    try plain.execute(lock)
    let stored = Task.detached { [store] in try store.insert([Samples.run("a")], receivedAt: Samples.receivedAt) }
    try await Task.sleep(for: .milliseconds(100))
    try plain.execute("COMMIT")
    #expect(try await stored.value == 1)
    #expect(try store.observations(ObservationQuery()) == [Samples.run("a")])
  }

  @Test func aReadWaitsForTheLockOfAnotherConnection() async throws {
    _ = try store.insert([Samples.run("a")], receivedAt: Samples.receivedAt)
    try plain.execute("BEGIN EXCLUSIVE")
    let read = Task.detached { [store] in try store.observations(ObservationQuery()) }
    try await Task.sleep(for: .milliseconds(100))
    try plain.execute("COMMIT")
    #expect(try await read.value == [Samples.run("a")])
  }
}
