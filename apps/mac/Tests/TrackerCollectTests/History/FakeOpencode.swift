import Foundation
import Synchronization
import Testing
import TrackerCore

struct SampleMessage: Equatable {
  let id: String
  let type: String
  let at: Int64
  var isAutomation = false

  var json: String {
    let metadata = isAutomation ? #","metadata":{"automation":{"id":"aut_1"}}"# : ""
    let text = type == "idle" ? #""outcome":"succeeded""# : #""text":"Sample prompt""#
    return #"{"id":"\#(id)","type":"\#(type)","time":{"created":\#(at)},\#(text)\#(metadata)}"#
  }
}

struct SampleSession {
  let id: String
  var folder = "/work/client-a"
  var parentID: String?
  var title: String?
  var isFork = false
  var created: Int64
  var updated: Int64
  var messages: [SampleMessage] = []

  var json: String {
    let optional = [
      parentID.map { #""parentID":"\#($0)""# }, title.map { #""title":"\#($0)""# },
      isFork ? #""fork":{"sessionID":"ses_original","boundary":{"type":"through","messageID":"msg_0"}}"# : nil,
    ].compactMap { $0.map { $0 + "," } }.joined()
    return #"{"id":"\#(id)",\#(optional)"projectID":"prj_a","location":{"directory":"\#(folder)"},"#
      + #""time":{"created":\#(created),"updated":\#(updated)}}"#
  }
}

/// Answers as opencode does, from sessions that a test can change between two calls.
final class FakeOpencode: OpencodeRunning {
  private struct State {
    var sessions: [String: SampleSession]
    var calls: [HistoryCall] = []
    var running = 0
  }

  typealias Answer = @Sendable (HistoryCall, FakeOpencode) async throws -> CommandOutput?

  private let state: Mutex<State>
  private let longestPage: Int
  private let answer: Answer

  var calls: [HistoryCall] { state.withLock { $0.calls } }

  /// `answer` runs before each call is answered, and its result is given instead of the usual one.
  init(_ sessions: [SampleSession], longestPage: Int = 200, answer: @escaping Answer = { _, _ in nil }) {
    self.longestPage = longestPage
    state = Mutex(State(sessions: Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })))
    self.answer = answer
  }

  static func output(_ text: String, exitCode: Int32 = 0) -> CommandOutput {
    CommandOutput(exitCode: exitCode, stdout: Data(text.utf8), stderr: Data())
  }

  static let failure = CommandOutput(exitCode: 1, stdout: Data(), stderr: Data("no such page".utf8))

  func change(_ id: String, _ change: @Sendable (inout SampleSession) -> Void) {
    state.withLock { state in
      guard var session = state.sessions[id] else { return }
      change(&session)
      state.sessions[id] = session
    }
  }

  func add(_ session: SampleSession) { state.withLock { $0.sessions[session.id] = session } }
  func remove(_ id: String) { state.withLock { $0.sessions[id] = nil } }

  func run(_ arguments: [String]) async throws -> CommandOutput {
    guard let call = HistoryCall(arguments) else {
      Issue.record("opencode was asked for \(arguments)")
      throw NotARead()
    }
    let isAlone = state.withLock { state in
      state.calls.append(call)
      state.running += 1
      return state.running == 1
    }
    defer { state.withLock { $0.running -= 1 } }
    #expect(isAlone, "two calls at once")
    if let given = try await answer(call, self) { return given }
    guard let limit = Int(call.parameters["limit"] ?? "50"), (1...200).contains(limit),
      call.cursor == nil || call.parameters["order"] == nil
    else { return Self.failure }
    let length = min(limit, longestPage)
    return state.withLock { state in
      call.isSessionList
        ? Self.sessionPage(Array(state.sessions.values), call, length)
        : Self.messagePage(state.sessions[call.sessionID ?? ""], call, length)
    }
  }

  func version() async throws -> String { throw NotARead() }
  func configDirectory() async throws -> String { throw NotARead() }

  /// In the order of the updates. A cursor names the last session given, so what is updated later can be given again,
  /// or be passed over.
  private static func sessionPage(_ sessions: [SampleSession], _ call: HistoryCall, _ limit: Int) -> CommandOutput {
    let anchor = call.cursor?.split(separator: "|").map(String.init)
    let isAscending = (anchor?[0] ?? call.parameters["order"]) == "asc"
    let ordered = sessions.sorted { one, other in
      isAscending
        ? (one.updated, one.id) < (other.updated, other.id) : (one.updated, one.id) > (other.updated, other.id)
    }
    let rest = ordered.drop { session in
      guard let anchor, let time = Int64(anchor[1]) else { return false }
      let isUpToAnchor =
        isAscending
        ? (session.updated, session.id) <= (time, anchor[2]) : (session.updated, session.id) >= (time, anchor[2])
      return isUpToAnchor
    }
    let page = rest.prefix(limit)
    let next = page.last.map { "\(isAscending ? "asc" : "desc")|\($0.updated)|\($0.id)" }
    return output(list(page.map(\.json), next: next))
  }

  private static func messagePage(_ session: SampleSession?, _ call: HistoryCall, _ limit: Int) -> CommandOutput {
    guard let session else { return failure }
    let ordered = session.messages.filter { $0.type == call.type }.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    let rest = ordered[(call.cursor.flatMap(Int.init) ?? 0)...]
    let page = rest.prefix(limit)
    return output(list(page.map(\.json), next: page.isEmpty ? nil : String(page.endIndex)))
  }

  /// Only an empty page has no cursor, so every list that is not empty ends with one more page.
  static func list(_ items: [String], next: String?) -> String {
    #"{"data":[\#(items.joined(separator: ","))],"cursor":{"previous":null,"next":\#(next.map { #""\#($0)""# } ?? "null")}}"#
  }
}
