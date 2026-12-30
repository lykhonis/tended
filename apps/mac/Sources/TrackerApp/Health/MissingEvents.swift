import TrackerCore

/// What could not be recorded: a sentence, and each reason that occurred.
struct MissingEvents: Equatable {
  /// It only tells whether there is more than before. Every location that is open in opencode counts the same loss, so it
  /// is no number of events, and none is shown.
  let total: Int
  let sentence = "Some activity could not be recorded"
  let reasons: [String]

  /// `nil` when nothing is missing.
  init?(_ ingest: IngestHealth) {
    let found =
      IngestIssueReason.allCases.map { (Self.label($0), ingest.issues[$0, default: 0]) }
      + DropReason.allCases.map { (Self.label($0), ingest.droppedLines[$0, default: 0]) }
    total = found.reduce(0) { $0 + $1.1 }
    guard total > 0 else { return nil }
    reasons = found.filter { $0.1 > 0 }.map(\.0)
  }

  private static func label(_ reason: IngestIssueReason) -> String {
    switch reason {
    case .damaged: "Cut off"
    case .notJSON: "Not readable"
    case .unsupportedVersion: "Written by another version"
    case .unknownKind: "Unknown kind"
    case .wrongShape: "Unexpected content"
    case .oversized: "Too long to store"
    }
  }

  private static func label(_ reason: DropReason) -> String {
    switch reason {
    case .writeFailed: "Could not be written"
    case .sizeLimit: "Storage folder full"
    case .oversized: "Too long to write"
    case .unexpectedEvent: "Unexpected event from opencode"
    case .callFailed: "No answer from opencode"
    }
  }
}
