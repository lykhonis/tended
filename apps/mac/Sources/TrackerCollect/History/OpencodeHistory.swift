import Foundation
import TrackerCore

/// Reads the sessions of opencode and their messages. Each list is read to its end, or this throws.
public struct OpencodeHistory: Sendable {
  /// The most that opencode gives in one answer.
  private static let pageSize = 200

  let opencode: any OpencodeRunning

  public init(opencode: any OpencodeRunning) {
    self.opencode = opencode
  }

  /// Every session once, as it was listed last. The one updated longest ago comes first, so a session that is updated
  /// between two pages moves to the end and is listed again. The other way round it could be missed.
  func sessions() async throws -> [ListedSession] {
    let listed: [ListedSession] = try await list("session.list")
    return Dictionary(listed.map { ($0.id, $0) }, uniquingKeysWith: { $1 }).values.sorted { $0.id < $1.id }
  }

  /// Those of every type, in no order.
  func messages(of session: PastSession) async throws -> [PastMessage] {
    var messages: [PastMessage] = []
    for type in PastMessageType.allCases {
      messages += try await list("session.message.list", ["sessionID=\(session.id)", "type=\(type.rawValue)"])
    }
    return messages
  }

  /// Every item of a list, such as `session.list`. A filter is a parameter of the operation, as `name=value`.
  public func list<Item: Decodable>(_ operation: String, _ filters: [String] = []) async throws -> [Item] {
    var items: [Item] = []
    var asked: Set<String> = []
    var position = "order=asc"
    while true {
      let page: HistoryPage<Item> = try await answer(operation, filters + ["limit=\(Self.pageSize)", position])
      items += page.items
      guard let cursor = page.nextCursor else { return items }
      // It would give the same page again, so the end of the list cannot be reached.
      guard asked.insert(cursor).inserted else { throw OpencodeError.unexpectedOutput }
      position = "cursor=\(cursor)"
    }
  }

  private func answer<Answer: Decodable>(_ operation: String, _ parameters: [String]) async throws -> Answer {
    try Task.checkCancellation()
    let output = try await opencode.run(["api", operation] + parameters.flatMap { ["--param", $0] })
      .successfulOutput()
    // The answer can be large, and its text is not kept.
    return try autoreleasepool {
      do {
        return try JSONDecoder().decode(Answer.self, from: output)
      } catch {
        throw OpencodeError.unexpectedOutput
      }
    }
  }
}
