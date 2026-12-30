import Foundation
import Synchronization
import Testing
import TrackerCore

/// A session whose answers cannot be used is skipped as a whole, and only that session.
@Suite struct HistoryFailureTests {
  enum Fault: CaseIterable, Sendable {
    case exitCode, noAnswer, timeOut, notStarted
    case notJSON, noList, noCursor, wrongTime, noTime, impossibleTime, otherType, wrongMetadata

    var reason: ImportSkipReason {
      switch self {
      case .exitCode, .noAnswer, .timeOut, .notStarted: .commandFailed
      case .notJSON, .noList, .noCursor, .wrongTime, .noTime, .impossibleTime, .otherType, .wrongMetadata:
        .unexpectedOutput
      }
    }

    func answer(type: String) throws -> CommandOutput {
      func message(_ rest: String) -> CommandOutput {
        FakeOpencode.output(FakeOpencode.list([#"{"id":"msg_x",\#(rest)}"#], next: nil))
      }
      switch self {
      case .exitCode: return FakeOpencode.failure
      // What was printed before a failure does not count.
      case .noAnswer: return FakeOpencode.output(FakeOpencode.list([], next: nil), exitCode: 2)
      case .timeOut: throw OpencodeError.timedOut
      case .notStarted: throw CocoaError(.executableLoad)
      case .notJSON: return FakeOpencode.output("Starting…")
      case .noList: return FakeOpencode.output(#"{"cursor":{}}"#)
      case .noCursor: return FakeOpencode.output(#"{"data":[]}"#)
      case .wrongTime: return message(#""type":"\#(type)","time":{"created":"9:00"}"#)
      case .noTime: return message(#""type":"\#(type)""#)
      case .impossibleTime: return message(#""type":"\#(type)","time":{"created":-5}"#)
      case .otherType: return message(#""type":"assistant","time":{"created":\#(time(9))}"#)
      case .wrongMetadata: return message(#""type":"\#(type)","time":{"created":\#(time(9))},"metadata":null"#)
      }
    }
  }

  private static let types = ["user", "synthetic", "idle"]

  private static func session(_ id: String, messages: Int = 5) -> SampleSession {
    SampleSession(
      id: id, created: time(9), updated: time(16, 59),
      messages: (0..<messages).flatMap { number in
        types.enumerated().map { offset, type in
          SampleMessage(
            id: "msg_\(id)_\(number)_\(offset)", type: type, at: time(9, Int64(number), Int64(offset) * 10))
        }
      })
  }

  @Test(arguments: Fault.allCases, types)
  func aFaultOnAnyPageSkipsThatSession(fault: Fault, type: String) async throws {
    for page in [nil, "2", "4"] as [String?] {
      let bench = try HistoryBench()
      let opencode = FakeOpencode(["ses_a", "ses_b", "ses_c"].map { Self.session($0) }, longestPage: 2) { call, _ in
        guard call.sessionID == "ses_b", call.type == type, call.cursor == page else { return nil }
        return try fault.answer(type: type)
      }
      let summary = try await bench.run(opencode)
      #expect(try bench.stored("ses_b").isEmpty)
      #expect(try bench.stored("ses_a").count == 16 && bench.stored("ses_c").count == 16)
      #expect(try bench.imports.imports().map(\.sessionIDs) == [["ses_a", "ses_c"]])
      #expect(summary.sessionsStored == 2 && summary.observationsStored == 32)
      #expect(summary.skipped[fault.reason] == 1 && summary.skipped.values.reduce(0, +) == 1)
      #expect(Set(summary.skipped.keys) == Set(ImportSkipReason.allCases))
    }
  }

  @Test func aSkippedSessionKeepsItsLiveFacts() async throws {
    let bench = try HistoryBench()
    try bench.record(Live.prompt("msg_live", "ses_a", time(10)))
    let opencode = FakeOpencode([Self.session("ses_a")]) { call, _ in call.type == "idle" ? FakeOpencode.failure : nil }
    try await bench.run(opencode)
    #expect(try bench.effective().map(\.id) == ["evt_prompt_msg_live"])
  }

  @Test(arguments: [
    #""projectID":"prj_a","time":{"created":\#(time(9)),"updated":\#(time(10))}"#,
    #""projectID":"prj_a","location":{"directory":"/work"},"time":{"created":\#(time(9))}"#,
    #""projectID":"prj_a","location":{"directory":"/work"},"title":null,"time":{"created":\#(time(9)),"updated":\#(time(10))}"#,
    // A title that was cut inside an emoji.
    #""projectID":"prj_a","location":{"directory":"/work"},"title":"Cut \ud83d","time":{"created":\#(time(9)),"updated":\#(time(10))}"#,
    #""projectID":"prj_a","location":{"directory":"/work"},"parentID":7,"time":{"created":\#(time(9)),"updated":\#(time(10))}"#,
    #""projectID":"prj_a","location":{"directory":"/work"},"fork":true,"time":{"created":\#(time(9)),"updated":\#(time(10))}"#,
    #""projectID":"prj_a","location":{"directory":"/work"},"time":{"created":-1,"updated":\#(time(10))}"#,
  ])
  func aListedSessionThatCannotBeReadIsSkipped(fields: String) async throws {
    let bench = try HistoryBench()
    let good = SampleSession(id: "ses_b", created: time(9), updated: time(10))
    let opencode = FakeOpencode([good]) { call, _ in
      guard call.isSessionList else { return nil }
      // A session that is updated in between is listed twice, and is still one session.
      let listed = [#"{"id":"ses_a",\#(fields)}"#, good.json, #"{"id":"ses_a",\#(fields)}"#]
      return FakeOpencode.output(FakeOpencode.list(listed, next: nil))
    }
    let summary = try await bench.run(opencode)
    #expect(summary.skipped == [.commandFailed: 0, .unexpectedOutput: 1])
    #expect(try bench.imports.imports().map(\.sessionIDs) == [["ses_b"]])
  }

  @Test(arguments: [nil, 1] as [Int?])
  func withoutTheWholeSessionListNothingIsStored(failingPage: Int?) async throws {
    let sessions = (0..<250).map { SampleSession(id: "ses_\($0)", created: time(9), updated: time(10)) }
    let failing = FakeOpencode(sessions) { call, _ in
      call.isSessionList && (call.cursor != nil) == (failingPage != nil) ? FakeOpencode.failure : nil
    }
    let damaged = FakeOpencode(sessions) { call, _ in
      call.isSessionList && (call.cursor != nil) == (failingPage != nil) ? FakeOpencode.output("{}") : nil
    }
    let bench = try HistoryBench()
    await #expect(throws: OpencodeError.commandFailed(exitCode: 1, stderr: "no such page")) {
      try await bench.run(failing)
    }
    await #expect(throws: OpencodeError.unexpectedOutput) { try await bench.run(damaged) }
    #expect(try bench.stored().isEmpty && bench.imports.imports().isEmpty)
  }

  @Test func aStoreThatFailsStopsTheImport() async throws {
    let bench = try HistoryBench()
    let stores = StoppingStores(bench: bench) { if $0 == .beforeInsert { throw Stop() } }
    let opencode = FakeOpencode([Self.session("ses_a", messages: 1), Self.session("ses_b", messages: 1)])
    await #expect(throws: Stop.self) {
      try await bench.importer(opencode, observations: stores, imports: stores).run(range: HistoryBench.range)
    }
    #expect(try bench.stored().isEmpty && bench.imports.imports().isEmpty)
  }
}
