import Testing
import TrackerCore

/// In a process of its own, because the other tests move the memory of this one by more than the limit.
@Suite struct HistorySizeTests {
  @Test func onlyTheMessagesOfOneSessionAreHeld() async {
    await #expect(processExitsWith: .success) {
      let growth = try await SizeRun(sessions: 100, messagesPerSession: 400).memoryGrowth()
      #expect(growth < 24 * 1024 * 1024)
    }
  }
}

struct SizeRun {
  let sessions: Int
  let messagesPerSession: Int

  func memoryGrowth() async throws -> UInt64 {
    let bench = try HistoryBench()
    let memory = MemoryGrowth()
    let listed = (0..<sessions).map { SampleSession(id: "ses_\($0)", created: time(9), updated: time(16)) }
    let opencode = FakeOpencode(listed) { call, _ in
      try memory.sample()
      guard let session = call.sessionID, let type = call.type else { return nil }
      return page(of: session, type, from: call.cursor.flatMap(Int.init) ?? 0)
    }
    let summary = try await bench.run(opencode)
    #expect(summary.sessionsStored == sessions)
    #expect(summary.observationsStored == sessions * (1 + messagesPerSession / 2 * 3))
    return memory.bytes
  }

  /// Made when it is asked for, so that the test does not hold what the importer must not hold. A prompt has a long
  /// text.
  private func page(of session: String, _ type: String, from start: Int) -> CommandOutput {
    let count = type == "synthetic" ? 0 : messagesPerSession / 2
    let end = min(start + 200, count)
    let text = type == "user" ? #","text":"\#(String(repeating: "Sample ", count: 600))""# : ""
    let messages = (start..<end).map { index in
      let at = time(9) + Int64(index) * 10 + (type == "idle" ? 5 : 0)
      return #"{"id":"msg_\#(session)_\#(type)_\#(index)","type":"\#(type)","time":{"created":\#(at)}\#(text)}"#
    }
    return FakeOpencode.output(FakeOpencode.list(messages, next: end < count ? String(end) : nil))
  }
}
