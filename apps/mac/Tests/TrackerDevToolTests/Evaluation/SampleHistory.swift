import Foundation
import Synchronization
import Testing
import TrackerCore

/// Invented sessions, given as opencode gives them.
struct SampleHistory: OpencodeRunning {
  struct Message {
    let type: String
    let at: Int64
    var isAutomation = false
    /// Of a step of the agent, the type `assistant`.
    var completed: Int64?
  }

  struct Session {
    let id: String
    var parentID: String?
    let messages: [Message]
  }

  static let title = "Confidential launch"
  static let folder = "/Users/example/work/secret-client"

  /// How opencode fails to give the steps of a session.
  enum StepsFailure {
    case command, repeatedCursor
  }

  private final class Counter: Sendable {
    let calls = Mutex(0)
  }

  let sessions: [Session]
  var failures: [String: StepsFailure] = [:]
  private let failing = Counter()

  init(sessions: [Session], failures: [String: StepsFailure] = [:]) {
    self.sessions = sessions
    self.failures = failures
  }

  /// `time` is that of 2026-01-05 in Berlin, an hour before GMT, or of a later day.
  static func at(_ time: String, day: String = "2026-01-05") -> Int64 {
    guard let date = try? Date("\(day)T\(time):00+01:00", strategy: .iso8601) else {
      preconditionFailure("not a time: \(time)")
    }
    return Int64(date.timeIntervalSince1970) * 1000
  }

  func run(_ arguments: [String]) async throws -> CommandOutput {
    let parameters = Set(arguments)
    if parameters.contains("type=assistant"),
      let failure = failures.first(where: { parameters.contains("sessionID=\($0.key)") })?.value
    {
      return failed(failure)
    }
    let items =
      switch arguments[1] {
      case "session.list": sessions.map(json)
      default:
        sessions.filter { parameters.contains("sessionID=\($0.id)") }.flatMap { session in
          session.messages.enumerated().filter { parameters.contains("type=\($0.element.type)") }
            .map { json($0.element, id: "msg_\(session.id)_\($0.offset)") }
        }
      }
    // One item on each page, so nothing that reads only the first is right.
    let position = arguments.last.flatMap { $0.hasPrefix("cursor=") ? Int($0.dropFirst(7)) : nil } ?? 0
    let next = position + 1 < items.count ? #""next":"\#(position + 1)""# : ""
    let page = #"{"data":[\#(items.dropFirst(position).prefix(1).joined())],"cursor":{\#(next)}}"#
    return CommandOutput(exitCode: 0, stdout: Data(page.utf8), stderr: Data())
  }

  private func failed(_ failure: StepsFailure) -> CommandOutput {
    let calls = failing.calls.withLock { calls in
      calls += 1
      return calls
    }
    let isAskedForEver = calls > 50
    if isAskedForEver { Issue.record("the same page is asked for again and again") }
    return CommandOutput(
      exitCode: failure == .command || isAskedForEver ? 1 : 0,
      stdout: Data(#"{"data":[],"cursor":{"next":"same"}}"#.utf8), stderr: Data(Self.folder.utf8))
  }

  func version() async throws -> String { throw OpencodeError.notFound }
  func configDirectory() async throws -> String { throw OpencodeError.notFound }

  private func json(_ message: Message, id: String) -> String {
    let metadata = message.isAutomation ? #","metadata":{"automation":{}}"# : ""
    let completed = message.completed.map { #","completed":\#($0)"# } ?? ""
    return #"{"id":"\#(id)","type":"\#(message.type)","time":{"created":\#(message.at)\#(completed)}\#(metadata)}"#
  }

  private func json(_ session: Session) -> String {
    let times = session.messages.map(\.at)
    let parent = session.parentID.map { #""parentID":"\#($0)","# } ?? ""
    return #"{"id":"\#(session.id)",\#(parent)"title":"\#(Self.title)","projectID":"prj_a","#
      + #""location":{"directory":"\#(Self.folder)"},"#
      + #""time":{"created":\#(times.min() ?? 0),"updated":\#(times.max() ?? 0)}}"#
  }
}
