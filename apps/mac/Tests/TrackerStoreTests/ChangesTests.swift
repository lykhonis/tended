import Testing
import TrackerCore
import TrackerStore

@Suite struct ChangesTests {
  private let file: TemporaryDatabase
  private let database: TrackerDatabase

  init() throws {
    file = try TemporaryDatabase()
    database = try file.open()
  }

  private typealias Write = @Sendable (TrackerDatabase) throws -> Void

  private static let writes: [(String, Write)] = [
    ("insert", { _ = try ObservationStore(database: $0).insert([Samples.run("a")], receivedAt: 1) }),
    ("store", { _ = try ObservationStore(database: $0).store(Samples.batch([])) }),
    ("startRun", { _ = try RunStore(database: $0).startRun(at: 1) }),
    ("add", { try CorrectionStore(database: $0).add(SampleCorrections.exclude("cor-b")) }),
    ("revert", { try CorrectionStore(database: $0).revert(correctionID: "cor-a", at: 50) }),
    (
      "recordImport",
      { try ImportStore(database: $0).recordImport(range: TimeRange(start: 1, end: 2), sessionIDs: [], at: 3) }
    ),
    (
      "saveSnapshot",
      {
        try SnapshotStore(database: $0).saveSnapshot(
          ReportSnapshot(
            id: "report-1", clientID: "client-a", startDay: "2026-01-01", endDay: "2026-01-01", lines: [], createdAt: 1)
        )
      }
    ),
    (
      "appendConfigVersion",
      {
        _ = try ConfigStore(database: $0).appendConfigVersion(
          source: "", document: SampleConfig.document(rate: "1"), origin: .app, acceptedAt: 1,
          acceptedDay: "2026-01-01", applyFrom: nil, fileSHA256: nil)
      }
    ),
    ("setConfigFileHash", { try ConfigStore(database: $0).setConfigFileHash("hash") }),
  ]

  /// Waits for one element, and gives false when none comes in time.
  private func fires(_ stream: AsyncStream<Void>, within time: Duration = .seconds(5)) async -> Bool {
    await withTaskGroup { group in
      group.addTask {
        var iterator = stream.makeAsyncIterator()
        return await iterator.next() != nil
      }
      group.addTask {
        try? await Task.sleep(for: time)
        return false
      }
      defer { group.cancelAll() }
      return await group.next() ?? false
    }
  }

  @Test(arguments: writes.map(\.0))
  func everyWriteIsToldToEveryListener(name: String) async throws {
    try CorrectionStore(database: database).add(SampleCorrections.exclude("cor-a"))
    let loader = CalculationLoader(database: database)
    let (one, other) = (loader.changes, loader.changes)
    let write = try #require(Self.writes.first { $0.0 == name }?.1)
    try write(database)
    #expect(await fires(one))
    #expect(await fires(other))
  }

  @Test func whatChangesNothingIsNotTold() async throws {
    let observations = ObservationStore(database: database)
    _ = try observations.insert([Samples.run("a")], receivedAt: 1)
    let changes = CalculationLoader(database: database).changes
    _ = try observations.observations(ObservationQuery())
    _ = try observations.insert([Samples.run("a")], receivedAt: 1)
    #expect(throws: (any Error).self) { try observations.insert([Samples.invalid], receivedAt: 1) }
    #expect(await fires(changes, within: .milliseconds(200)) == false)
  }

  @Test func theWriteIsStoredWhenItIsTold() async throws {
    let changes = CalculationLoader(database: database).changes
    let store = ObservationStore(database: database)
    let writing = Task.detached { try store.insert([Samples.run("a")], receivedAt: 1) }
    #expect(await fires(changes))
    #expect(try store.observations(ObservationQuery()) == [Samples.run("a")])
    _ = try await writing.value
  }
}
