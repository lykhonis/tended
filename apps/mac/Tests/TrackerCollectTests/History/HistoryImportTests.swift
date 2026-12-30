import Foundation
import Testing
import TrackerCollect
import TrackerCore

/// What an import makes of the answers in the fixture files.
@Suite struct HistoryImportTests {
  private struct Fact: Equatable, CustomStringConvertible {
    let id: String
    let at: Int64
    let data: ObservationData

    init(_ id: String, _ at: Int64, _ data: ObservationData) {
      self.id = id
      self.at = at
      self.data = data
    }

    var description: String { "\(id) \(at) \(data)" }
  }

  private static func prompt(_ message: String, _ at: Int64, automation: Bool = false) -> Fact {
    Fact("imp-\(message)-prompt.sent", at, .promptSent(messageID: message, automation: automation))
  }

  private static func start(_ message: String, _ at: Int64) -> Fact {
    Fact("imp-\(message)-run.started", at, .runStarted)
  }
  private static func end(_ message: String, _ at: Int64) -> Fact {
    Fact("imp-\(message)-run.ended", at, .runEnded(outcome: .unknown))
  }

  private let bench: HistoryBench

  init() throws {
    bench = try HistoryBench()
  }

  /// All but its `session.seen`.
  private func facts(_ session: String) throws -> [Fact] {
    try bench.stored(session).filter { $0.data.kind != .sessionSeen }.map { Fact($0.id, $0.at, $0.data) }
  }

  @Test func everySessionThatExistedAndWasUpdatedInTheRangeIsTaken() async throws {
    let summary = try await bench.run(FixtureOpencode())

    let sessions: Set = [
      "ses_plain", "ses_parent", "ses_child", "ses_fork", "ses_open", "ses_renamed", "ses_moved", "ses_twin",
      "ses_long",
    ]
    #expect(Set(try bench.stored().compactMap(\.sessionID)) == sessions)
    #expect(try bench.imports.imports() == [ImportRecord(range: HistoryBench.range, sessionIDs: sessions)])
    #expect(
      summary
        == ImportSummary(
          range: HistoryBench.range, sessionsStored: 9, observationsStored: try bench.stored().count,
          skipped: [.commandFailed: 0, .unexpectedOutput: 0]))
    #expect(try bench.stored().allSatisfy { $0.source == .historyImport })
  }

  @Test(arguments: [
    (time(9), time(9, 0, 0, 1), true), (time(9, 0, 0, 1), time(10), false), (time(8), time(9), false),
    (time(8), time(9, 0, 0, 1), true), (time(10), time(11), false),
  ])
  func theRangeIncludesItsStartAndNotItsEnd(start: Int64, end: Int64, isTaken: Bool) async throws {
    let session = SampleSession(id: "ses_a", created: time(9), updated: time(9))
    try await bench.run(FakeOpencode([session]), TimeRange(start: start, end: end))
    #expect(try bench.stored().isEmpty != isTaken)
  }

  @Test func aSessionIsSeenOnceWithAllItHasAtItsLastUpdate() async throws {
    try await bench.run(FixtureOpencode())
    func seen(_ session: String, _ at: Int64, _ facts: SessionFacts) throws {
      let expected = Observation(
        id: "imp-\(session)-seen-\(at)", source: .historyImport, at: at, sessionID: session, data: .sessionSeen(facts))
      #expect(try bench.stored(session, .sessionSeen) == [expected])
    }
    try seen(
      "ses_child", time(9, 45),
      SessionFacts(
        directory: "/work/client-a", projectID: "prj_a", parentID: "ses_parent", title: "Look for examples",
        createdAt: time(9, 35)))
    try seen(
      "ses_open", time(12, 40), SessionFacts(directory: "/work/client-b", projectID: "prj_b", createdAt: time(12)))
    // Its last update is after the range.
    try seen(
      "ses_long", time(20),
      SessionFacts(directory: "/work/client-a", projectID: "prj_a", title: "Long work", createdAt: time(-16)))
  }

  @Test func messagesGivePromptsRunsAndTheirEnds() async throws {
    try await bench.run(FixtureOpencode())
    #expect(
      try facts("ses_plain") == [
        Self.prompt("msg_plain_1", time(9)), Self.start("msg_plain_1", time(9)), Self.end("msg_plain_2", time(9, 10)),
        Self.prompt("msg_plain_3", time(9, 20)), Self.start("msg_plain_3", time(9, 20)),
        Self.prompt("msg_plain_4", time(9, 25)), Self.end("msg_plain_5", time(9, 40)),
        Self.start("msg_plain_6", time(10)), Self.prompt("msg_plain_7", time(10, 2)),
        Self.end("msg_plain_8", time(10, 10)),
      ])
  }

  @Test func anOpenRunHasASignOfLifeAtTheLastUpdate() async throws {
    try await bench.run(FixtureOpencode())
    #expect(
      try facts("ses_open") == [
        Self.prompt("msg_open_1", time(12)), Self.start("msg_open_1", time(12)), Self.end("msg_open_2", time(12, 5)),
        Self.prompt("msg_open_3", time(12, 30), automation: true), Self.start("msg_open_3", time(12, 30)),
        Fact("imp-ses_open-alive-\(time(12, 40))", time(12, 40), .runAlive),
      ])
    #expect(try bench.stored(nil, .runAlive).count == 1)
  }

  @Test func theCopiesInAForkAreSkipped() async throws {
    try await bench.run(FixtureOpencode())
    #expect(
      try facts("ses_fork") == [
        Self.prompt("msg_fork_5", time(11)), Self.start("msg_fork_5", time(11)), Self.end("msg_fork_6", time(11, 10)),
        Self.start("msg_fork_7", time(11, 20)), Self.end("msg_fork_8", time(11, 30)),
      ])
  }

  @Test func aSessionThatIsNoForkKeepsMessagesOlderThanItself() async throws {
    let messages = [SampleMessage(id: "msg_a", type: "user", at: time(9, 30))]
    let session = SampleSession(id: "ses_a", created: time(10), updated: time(11), messages: messages)
    try await bench.run(FakeOpencode([session]))
    #expect(try bench.stored("ses_a", .promptSent).count == 1)
  }

  @Test func twoPromptsInOneMillisecondStartOneRun() async throws {
    try await bench.run(FixtureOpencode())
    #expect(
      try facts("ses_twin") == [
        Self.prompt("msg_twin_1", time(15)), Self.start("msg_twin_1", time(15)), Self.prompt("msg_twin_2", time(15)),
        Self.end("msg_twin_3", time(15, 5)),
      ])
  }

  @Test func onlyWhatHappenedInTheRangeIsWritten() async throws {
    // The run that starts at 9:20 goes on until 9:40, the one before it ended at 9:10.
    try await bench.run(FixtureOpencode(), TimeRange(start: time(9, 25), end: time(9, 40)))
    #expect(try facts("ses_plain") == [Self.prompt("msg_plain_4", time(9, 25))])
    try await bench.run(FixtureOpencode(), TimeRange(start: time(9, 40), end: time(10, 2)))
    #expect(
      try facts("ses_plain") == [
        Self.prompt("msg_plain_4", time(9, 25)), Self.end("msg_plain_5", time(9, 40)),
        Self.start("msg_plain_6", time(10)),
      ])
  }

  @Test func theSignOfLifeOfALaterRunIsNotWritten() async throws {
    try await bench.run(FixtureOpencode(), TimeRange(start: time(12), end: time(12, 40)))
    #expect(try bench.stored("ses_open", .runAlive).isEmpty)
    try await bench.run(FixtureOpencode(), TimeRange(start: time(12, 40), end: time(12, 41)))
    #expect(try bench.stored("ses_open", .runAlive).count == 1)
  }

  @Test func aSecondImportStoresNothingNew() async throws {
    try await bench.run(FixtureOpencode())
    let first = try bench.stored()
    let summary = try await bench.run(FixtureOpencode())
    #expect(summary.observationsStored == 0 && summary.sessionsStored == 9)
    #expect(try bench.stored() == first)
  }

  @Test func aSecondImportStoresANewTitle() async throws {
    func title() throws -> String? {
      Facts.sessions(observations: try bench.stored("ses_renamed")).first?.title
    }
    try await bench.run(FixtureOpencode())
    #expect(try title() == "New session")
    let summary = try await bench.run(FixtureOpencode(sessions: "sessions-later.json"))
    #expect(try title() == "Newsletter")
    #expect(summary.observationsStored == 1)
  }

  @Test func aSessionWithALiveMoveKeepsItsEarlierFolderBeforeTheMove() async throws {
    let first = SessionFacts(directory: "/work/client-a", projectID: "prj_a", createdAt: time(14))
    try bench.record(
      Live.fact("created", .sessionSeen(first), "ses_moved", time(14)),
      Live.fact(
        "moved", .sessionSeen(SessionFacts(directory: "/work/client-b", projectID: "prj_b")), "ses_moved", time(14, 20))
    )
    try await bench.run(FixtureOpencode())
    let folders = try #require(Facts.sessions(observations: try bench.effective("ses_moved")).first).folders
    #expect(
      folders == [
        FolderChange(at: time(14), directory: "/work/client-a"),
        FolderChange(at: time(14, 20), directory: "/work/client-b"),
        FolderChange(at: time(14, 40), directory: "/work/client-b"),
      ])
  }

  @Test func aSessionThatIsGoneKeepsItsLiveFacts() async throws {
    try bench.record(Live.prompt("msg_gone", "ses_gone", time(10)), Live.prompt("msg_plain_1", "ses_plain", time(9)))
    try await bench.run(FixtureOpencode())
    #expect(try bench.effective("ses_gone").map(\.id) == ["evt_prompt_msg_gone"])
    #expect(!(try bench.effective("ses_plain").contains { $0.source == .server }))
  }

  @Test func nothingOfATextIsStored() async throws {
    try await bench.run(FixtureOpencode())
    for observation in try bench.stored() {
      let stored = String(decoding: try JSONEncoder().encode(observation), as: UTF8.self)
      #expect(!stored.contains("Sample"))
    }
  }

  /// What has not happened yet cannot be imported, and a record of it would drop what will be recorded.
  @Test func anImportCoversNothingAfterItsOwnStart() async throws {
    let open = SampleSession(
      id: "ses_a", created: time(9), updated: time(9), messages: [SampleMessage(id: "msg_a", type: "user", at: time(9))]
    )
    let summary = try await bench.run(FakeOpencode([open]), now: time(12))
    let covered = TimeRange(start: time(9), end: time(12))
    #expect(summary.range == covered)
    #expect(try bench.imports.imports() == [ImportRecord(range: covered, sessionIDs: ["ses_a"])])
    try bench.record(Live.prompt("msg_b", "ses_a", time(13)))
    #expect(try bench.effective("ses_a", .promptSent).count == 2)
  }

  @Test(arguments: [
    (TimeRange(start: time(13), end: time(17)), time(12)), (TimeRange(start: time(12), end: time(17)), time(12)),
    (TimeRange(start: time(9), end: time(9)), time(12)), (TimeRange(start: time(10), end: time(9)), time(12)),
  ])
  func aRangeWithNothingToCoverIsRefusedBeforeAnythingIsRead(range: TimeRange, now: Int64) async throws {
    let opencode = FixtureOpencode()
    await #expect(throws: HistoryImportError.nothingToCover(range)) { try await bench.run(opencode, range, now: now) }
    #expect(opencode.calls.isEmpty)
    #expect(try bench.stored().isEmpty && bench.imports.imports().isEmpty)
  }
}
