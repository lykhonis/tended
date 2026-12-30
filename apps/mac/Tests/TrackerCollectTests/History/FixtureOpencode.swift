import Foundation
import Synchronization
import Testing
import TrackerCore
import TrackerTestSupport

/// Gives the answers of the fixture files, each by the cursor it was asked with.
final class FixtureOpencode: OpencodeRunning {
  private let sessions: String
  private let asked = Mutex<[HistoryCall]>([])

  var calls: [HistoryCall] { asked.withLock { $0 } }

  init(sessions: String = "sessions.json") {
    self.sessions = sessions
  }

  func run(_ arguments: [String]) async throws -> CommandOutput {
    let call = try #require(HistoryCall(arguments), "opencode was asked for \(arguments)")
    asked.withLock { $0.append(call) }
    let file = call.isSessionList ? sessions : "messages/\(try #require(call.sessionID)).json"
    let content = try JSONSerialization.jsonObject(
      with: Data(contentsOf: Fixtures.url("opencode-api/history").appending(path: file)))
    let lists = try #require(content as? [String: [String: Any]])
    let answer = try #require(lists[call.type ?? "sessions"]?[call.cursor ?? "first"])
    return CommandOutput(exitCode: 0, stdout: try JSONSerialization.data(withJSONObject: answer), stderr: Data())
  }

  func version() async throws -> String { throw NotARead() }
  func configDirectory() async throws -> String { throw NotARead() }
}
