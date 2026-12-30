import Foundation
import TrackerCore

/// What could not be recorded: a sentence, and how many for each reason that occurred.
struct MissingEvents: Equatable {
  struct Reason: Equatable, Identifiable {
    let label: String
    let count: String

    var id: String { label }
  }

  let total: Int
  let sentence: String
  let reasons: [Reason]

  /// `nil` when nothing is missing.
  init?(_ ingest: IngestHealth, locale: Locale) {
    let found =
      IngestIssueReason.allCases.map { (Self.label($0), ingest.issues[$0, default: 0]) }
      + DropReason.allCases.map { (Self.label($0), ingest.droppedLines[$0, default: 0]) }
    total = found.reduce(0) { $0 + $1.1 }
    guard total > 0 else { return nil }
    let format = IntegerFormatStyle<Int>.number.locale(locale)
    sentence = "\(total.formatted(format)) \(total == 1 ? "event" : "events") could not be recorded"
    reasons = found.filter { $0.1 > 0 }.map { Reason(label: $0.0, count: $0.1.formatted(format)) }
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
