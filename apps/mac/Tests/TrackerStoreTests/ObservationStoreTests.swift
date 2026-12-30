import Testing
import TrackerCore
import TrackerStore

@Suite struct ObservationStoreTests {
  private let file: TemporaryDatabase
  private let store: ObservationStore
  private let plain: PlainConnection

  init() throws {
    file = try TemporaryDatabase()
    store = ObservationStore(database: try file.open())
    plain = try PlainConnection(path: file.path)
  }

  @Test func aBatchStoresObservationsIssuesAndPosition() throws {
    let issue = Samples.issue(offset: 40, reason: .wrongShape)
    let stored = try store.store(Samples.batch([Samples.run("a"), Samples.run("b")], issues: [issue], position: 250))
    #expect(stored == 2)
    #expect(try store.observations(ObservationQuery()) == [Samples.run("a"), Samples.run("b")])
    #expect(
      try plain.rows("SELECT file, offset, reason, at FROM ingest_issue")
        == [[Samples.spoolFile, "40", "wrongShape", "1500"]])
    #expect(try store.spoolPosition(file: Samples.spoolFile) == 250)
    #expect(try plain.rows("SELECT DISTINCT received_at FROM observation") == [["\(Samples.receivedAt)"]])
  }

  @Test func aBatchWithARepeatedIssueStoresNothing() throws {
    _ = try store.store(Samples.batch([Samples.run("a")], issues: [Samples.issue(offset: 40)], position: 100))
    let refused = Samples.batch(
      [Samples.run("b")], issues: [Samples.issue(offset: 140), Samples.issue(offset: 40)], position: 200)
    #expect(throws: (any Error).self) { try store.store(refused) }
    #expect(try store.observations(ObservationQuery()) == [Samples.run("a")])
    #expect(try plain.rows("SELECT offset FROM ingest_issue") == [["40"]])
    #expect(try store.spoolPosition(file: Samples.spoolFile) == 100)
  }

  @Test func aBatchWithAnInvalidObservationStoresNothing() throws {
    let refused = Samples.batch([Samples.run("a"), Samples.invalid], issues: [Samples.issue(offset: 40)])
    #expect(throws: ObservationProblem.missingSession) { try store.store(refused) }
    try expectEmpty()
  }

  @Test func anIdentifierIsStoredOnceAndTheFirstStays() throws {
    #expect(try store.store(Samples.batch([Samples.run("a", at: 1000), Samples.run("a", at: 1001)])) == 1)
    #expect(try store.store(Samples.batch([Samples.run("a", at: 2000), Samples.run("b")], position: 200)) == 1)
    #expect(try store.insert([Samples.run("b", at: 3000)], receivedAt: 1) == 0)
    #expect(try store.observations(ObservationQuery()) == [Samples.run("a"), Samples.run("b")])
    #expect(try store.spoolPosition(file: Samples.spoolFile) == 200)
  }

  @Test func insertStoresEveryKindAsItWas() throws {
    let samples = try Samples.everyKind()
    #expect(Set(samples.map(\.data.kind)) == Set(ObservationKind.allCases))
    #expect(try store.insert(samples, receivedAt: Samples.receivedAt) == samples.count)
    #expect(try store.observations(ObservationQuery()) == samples.sorted { ($0.at, $0.id) < ($1.at, $1.id) })
    #expect(try plain.rows("SELECT DISTINCT received_at FROM observation") == [["\(Samples.receivedAt)"]])
    #expect(try store.insert(samples, receivedAt: Samples.receivedAt + 1) == 0)
  }

  @Test(arguments: [0, 1, 2])
  func insertRefusesAllWhenOneIsInvalid(position: Int) throws {
    var observations = [Samples.run("a"), Samples.run("b")]
    observations.insert(Samples.invalid, at: position)
    #expect(throws: ObservationProblem.missingSession) {
      try store.insert(observations, receivedAt: Samples.receivedAt)
    }
    try expectEmpty()
  }

  @Test func insertStoresNothingWhenTheDatabaseRefusesARow() throws {
    try plain.execute(
      """
      CREATE TRIGGER refuse_b BEFORE INSERT ON observation WHEN NEW.id = 'b'
      BEGIN SELECT RAISE(ABORT, 'refused'); END
      """)
    #expect(throws: (any Error).self) {
      try store.insert([Samples.run("a"), Samples.run("b")], receivedAt: Samples.receivedAt)
    }
    try expectEmpty()
  }

  @Test func callersAtTheSameTimeStoreEachObservationOnce() async throws {
    let observations = (0..<50).map { Samples.run("id-\($0)") }
    let stored = try await withThrowingTaskGroup { group in
      for _ in 0..<8 {
        group.addTask { [store] in try store.insert(observations, receivedAt: Samples.receivedAt) }
      }
      return try await group.reduce(0, +)
    }
    #expect(stored == observations.count)
  }

  @Test func observationsComeInTimeThenIdentifierOrder() throws {
    let unordered = [
      Samples.run("c", at: 2), Samples.run("b", at: 1), Samples.run("a", at: 2), Samples.run("d", at: 1),
    ]
    _ = try store.insert(unordered, receivedAt: Samples.receivedAt)
    #expect(try store.observations(ObservationQuery()).map(\.id) == ["b", "d", "a", "c"])
  }

  @Test(arguments: [
    (ObservationQuery(), ["a", "b", "c", "d"]),
    (ObservationQuery(range: TimeRange(start: 20, end: 40)), ["b", "c"]),
    (ObservationQuery(range: TimeRange(start: 20, end: 20)), []),
    (ObservationQuery(kinds: ["run.started"]), ["a", "b", "d"]),
    (ObservationQuery(kinds: ["run.started", "screen.locked"]), ["a", "b", "c", "d"]),
    (ObservationQuery(kinds: []), []),
    (ObservationQuery(sessionIDs: ["ses_first"]), ["a", "d"]),
    (ObservationQuery(sessionIDs: ["ses_first", "ses_second"]), ["a", "b", "d"]),
    (ObservationQuery(sessionIDs: []), []),
    (
      ObservationQuery(range: TimeRange(start: 0, end: 40), kinds: ["run.started"], sessionIDs: ["ses_first"]),
      ["a"]
    ),
  ])
  func aQueryIsHonouredFieldByField(query: ObservationQuery, expected: [String]) throws {
    _ = try store.insert(
      [
        Samples.run("a", at: 10), Samples.run("b", at: 20, session: "ses_second"), Samples.locked("c", at: 30),
        Samples.run("d", at: 40),
      ], receivedAt: Samples.receivedAt)
    #expect(try store.observations(query).map(\.id) == expected)
  }

  @Test(arguments: [("other", "run.started"), ("opencode.server", "other")])
  func aStoredRowThatIsNotAnObservationIsAnError(source: String, kind: String) throws {
    try plain.execute("INSERT INTO observation VALUES ('a', '\(source)', '\(kind)', 1, 'ses_first', '{}', 1)")
    #expect(throws: DecodingError.self) { try store.observations(ObservationQuery()) }
  }

  @Test func theSpoolPositionIsKeptPerFileUntilForgotten() throws {
    let other = SpoolBatch(file: "other.jsonl", observations: [], issues: [], position: 7, receivedAt: 1)
    #expect(try store.spoolPosition(file: Samples.spoolFile) == nil)
    _ = try store.store(Samples.batch([], position: 100))
    _ = try store.store(Samples.batch([], position: 200))
    _ = try store.store(other)
    #expect(try store.spoolPosition(file: Samples.spoolFile) == 200)
    try store.forgetSpoolFile(Samples.spoolFile)
    try store.forgetSpoolFile(Samples.spoolFile)
    #expect(try store.spoolPosition(file: Samples.spoolFile) == nil)
    #expect(try store.spoolPosition(file: "other.jsonl") == 7)
  }

  @Test func theSpoolFilesAreThoseWithAPosition() throws {
    #expect(try store.spoolFiles().isEmpty)
    _ = try store.store(Samples.batch([], position: 100))
    _ = try store.store(Samples.batch([], position: 200))
    _ = try store.store(SpoolBatch(file: "other.jsonl", observations: [], issues: [], position: 7, receivedAt: 1))
    #expect(try store.spoolFiles() == [Samples.spoolFile, "other.jsonl"])
    try store.forgetSpoolFile(Samples.spoolFile)
    #expect(try store.spoolFiles() == ["other.jsonl"])
  }

  @Test func healthOfAnEmptyDatabaseHasEveryReasonAtZero() throws {
    let expected = IngestHealth(
      issues: [.damaged: 0, .notJSON: 0, .unsupportedVersion: 0, .unknownKind: 0, .wrongShape: 0, .oversized: 0],
      droppedLines: [.writeFailed: 0, .sizeLimit: 0, .oversized: 0, .unexpectedEvent: 0, .callFailed: 0],
      lastActivityAt: nil)
    #expect(try store.ingestHealth() == expected)
  }

  @Test func healthCountsEveryReason() throws {
    let issues = IngestIssueReason.allCases.enumerated().flatMap { index, reason in
      (0...index).map { Samples.issue(offset: Int64(index * 10 + $0), reason: reason) }
    }
    let dropped = DropReason.allCases.enumerated().flatMap { index, reason in
      [
        Samples.dropped("dropped-\(index)-1", count: index + 1, reason: reason),
        Samples.dropped("dropped-\(index)-2", count: 100, reason: reason),
      ]
    }
    let woke = Observation(id: "woke", source: .presence, at: 9500, sessionID: nil, data: .systemWoke)
    let latest = [Samples.run("late", at: 9000), Samples.run("early", at: 10), woke]
    _ = try store.store(Samples.batch(dropped + latest, issues: issues))
    let expected = IngestHealth(
      issues: [.damaged: 1, .notJSON: 2, .unsupportedVersion: 3, .unknownKind: 4, .wrongShape: 5, .oversized: 6],
      droppedLines: [.writeFailed: 101, .sizeLimit: 102, .oversized: 103, .unexpectedEvent: 104, .callFailed: 105],
      lastActivityAt: 9000)
    #expect(try store.ingestHealth() == expected)
  }

  @Test func whatTheAppRecordsAboutItselfIsNoActivity() throws {
    let samples = try Samples.everyKind().filter { !$0.data.kind.meansActivity }
    #expect(!samples.isEmpty)
    _ = try store.insert(samples, receivedAt: Samples.receivedAt)
    #expect(try store.ingestHealth().lastActivityAt == nil)
  }

  private func expectEmpty() throws {
    for table in ["observation", "ingest_issue", "spool_position"] {
      #expect(try plain.dump(table).isEmpty, "\(table)")
    }
  }
}
