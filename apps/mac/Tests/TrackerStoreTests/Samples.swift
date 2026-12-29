import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

enum Samples {
  static let spoolFile = "server-101-0a1b2c3d4e5f.1768467600000.jsonl"
  static let receivedAt: Int64 = 1_768_467_700_000

  /// One observation or more of every kind.
  static func everyKind() throws -> [Observation] {
    let lines = try Data(contentsOf: Fixtures.url("spool/v1/valid.jsonl")).split(separator: UInt8(ascii: "\n"))
    return try lines.map { line in
      guard case .observation(let observation) = ObservationLine.parse(line) else {
        throw CocoaError(.fileReadCorruptFile)
      }
      return observation
    }
  }

  static func run(_ id: String, at: Int64 = 1000, session: String = "ses_first") -> Observation {
    Observation(id: id, source: .server, at: at, sessionID: session, data: .runStarted)
  }

  static func locked(_ id: String, at: Int64 = 1000) -> Observation {
    Observation(id: id, source: .presence, at: at, sessionID: nil, data: .screenLocked)
  }

  static func dropped(_ id: String, count: Int, reason: DropReason) -> Observation {
    Observation(id: id, source: .server, at: 1000, sessionID: nil, data: .spoolDropped(count: count, reason: reason))
  }

  /// A kind that concerns a session, without one.
  static let invalid = Observation(id: "invalid", source: .server, at: 1000, sessionID: nil, data: .runStarted)

  static func issue(offset: Int64, reason: IngestIssueReason = .notJSON) -> IngestIssue {
    IngestIssue(file: spoolFile, offset: offset, reason: reason, at: 1500)
  }

  static func batch(_ observations: [Observation], issues: [IngestIssue] = [], position: Int64 = 100) -> SpoolBatch {
    SpoolBatch(
      file: spoolFile, observations: observations, issues: issues, position: position, receivedAt: receivedAt)
  }
}
