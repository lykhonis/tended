import Testing
import TrackerCore

/// No page is left out, and none is asked for twice.
@Suite struct HistoryPagingTests {
  private static func call(_ session: String, _ type: String, cursor: String? = nil) -> HistoryCall {
    var parameters = ["sessionID": session, "type": type, "limit": "200"]
    if let cursor { parameters["cursor"] = cursor } else { parameters["order"] = "asc" }
    return HistoryCall(operation: "session.message.list", parameters: parameters)
  }

  @Test func aSessionWithThreePagesOfATypeIsImportedCompletely() async throws {
    let bench = try HistoryBench()
    let opencode = FixtureOpencode()
    try await bench.run(opencode)
    #expect(try bench.stored("ses_long", .promptSent).count == 450)
    #expect(try bench.stored("ses_long", .runStarted).count == 450)
    #expect(try bench.stored("ses_long", .runEnded).count == 450)

    #expect(
      opencode.calls.filter { $0.sessionID == "ses_long" } == [
        Self.call("ses_long", "user"), Self.call("ses_long", "user", cursor: "user-page-2"),
        Self.call("ses_long", "user", cursor: "user-page-3"), Self.call("ses_long", "synthetic"),
        Self.call("ses_long", "idle"), Self.call("ses_long", "idle", cursor: "idle-page-2"),
        Self.call("ses_long", "idle", cursor: "idle-page-3"),
      ])
    #expect(
      opencode.calls.filter { $0.sessionID == "ses_twin" }
        == ["user", "synthetic", "idle"].map { Self.call("ses_twin", $0) })
  }

  @Test(arguments: [199, 200, 201, 400, 401])
  func everySessionOfALongListIsTaken(count: Int) async throws {
    let bench = try HistoryBench()
    // Many share the time of their last update.
    let opencode = FakeOpencode(
      (0..<count).map { SampleSession(id: "ses_\($0)", created: time(9), updated: time(9, Int64($0 / 7) % 60)) })
    let summary = try await bench.run(opencode)
    #expect(summary.sessionsStored == count && summary.observationsStored == count)
    #expect(try bench.imports.imports().first?.sessionIDs.count == count)

    let lists = opencode.calls.filter(\.isSessionList)
    #expect(lists.first?.parameters == ["limit": "200", "order": "asc"])
    #expect(lists.dropFirst().allSatisfy { Set($0.parameters.keys) == ["limit", "cursor"] })
    #expect(lists.count == (count + 199) / 200 + 1)
  }

  @Test func anEmptyPageBeforeTheEndIsNotTheEnd() async throws {
    let bench = try HistoryBench()
    let session = SampleSession(id: "ses_a", created: time(9), updated: time(10))
    let message = SampleMessage(id: "msg_a", type: "user", at: time(9))
    let opencode = FakeOpencode([session]) { call, _ in
      guard call.type == "user" else { return nil }
      return FakeOpencode.output(
        call.cursor == nil ? FakeOpencode.list([], next: "more") : FakeOpencode.list([message.json], next: nil))
    }
    try await bench.run(opencode)
    #expect(try bench.stored("ses_a", .promptSent).count == 1)
  }

  /// opencode would give the same page for ever, and whether the list is complete cannot be told.
  @Test func aCursorIsNeverUsedTwice() async throws {
    let bench = try HistoryBench()
    let sessions = ["ses_a", "ses_b"].map { SampleSession(id: $0, created: time(9), updated: time(10)) }
    let opencode = FakeOpencode(sessions) { call, _ in
      guard call.sessionID == "ses_a", call.type == "idle" else { return nil }
      return FakeOpencode.output(FakeOpencode.list([], next: "again"))
    }
    let summary = try await bench.run(opencode)
    #expect(opencode.calls.filter { $0.sessionID == "ses_a" && $0.cursor == "again" }.count == 1)
    #expect(summary.skipped == [.commandFailed: 0, .unexpectedOutput: 1])
    #expect(try bench.imports.imports().map(\.sessionIDs) == [["ses_b"]])
  }

  @Test func aSessionListThatNeverEndsStopsTheImport() async throws {
    let bench = try HistoryBench()
    let opencode = FakeOpencode([]) { _, _ in FakeOpencode.output(FakeOpencode.list([], next: "again")) }
    await #expect(throws: OpencodeError.unexpectedOutput) { try await bench.run(opencode) }
    #expect(opencode.calls.count == 2)
    #expect(try bench.imports.imports().isEmpty)
  }
}
