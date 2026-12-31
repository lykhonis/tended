import Foundation
import TrackerCore

/// Counts and hours, and nothing that tells what the work was.
struct Evaluation {
  /// Hours on the clocks of all clients, added up.
  struct Time {
    let attention: Double
    let attendedWait: Double
    let agent: Double

    var total: Double { attention + attendedWait + agent }

    init(_ clock: [ClockSegment]) {
      func hours(_ category: ClockCategory) -> Double {
        clock.filter { $0.category == category }.reduce(0) { $0 + $1.range.hours }
      }
      attention = hours(.attention)
      attendedWait = hours(.attendedWait)
      agent = hours(.agent)
    }
  }

  let importedSessions: Int
  let skippedSessions: [ImportSkipReason: Int]
  let ownerPrompts: Int
  /// Those in a session that has a client.
  let mappedOwnerPrompts: Int
  /// Of sessions with a client. While the agent works, a prompt also comes in an open run.
  let openRuns: OpenRuns
  /// Those of them in which the agent was silent before the prompt, as after opencode died.
  let silentRuns: OpenRuns
  /// Left out of `silentRuns`, because the steps of the agent could not be read.
  let sessionsWithoutSteps: Int
  let time: Time
  let spread: ActivitySpread
  let calculated: ClientHours
  let expected: ClientHours

  var text: String {
    let skipped = ImportSkipReason.allCases.map { "\($0.rawValue) \(skippedSessions[$0] ?? 0)" }
    let differences = calculated.differences(from: expected)
    let lines =
      [
        "Sessions imported: \(importedSessions), skipped: \(skipped.joined(separator: ", "))",
        "Owner prompts imported: \(ownerPrompts), in sessions with a client: \(mappedOwnerPrompts)",
        "Calculated: \(Self.hours(time.total)) in \(calculated.cells.count) cells",
        "Expected: \(Self.hours(expected.total)) in \(expected.cells.count) cells",
        "Attention \(Self.hours(time.attention)), attended wait \(Self.hours(time.attendedWait)), "
          + "agent \(Self.hours(time.agent))",
        "Prompts sent while the run before them had no end: \(Self.text(openRuns))",
        "Of them after more than \(SignOfLife.timeoutSeconds) s without work of the agent: \(Self.text(silentRuns))",
        "Sessions left out of that count, because their steps could not be read: \(sessionsWithoutSteps)",
        "Cells that differ by more than \(ClientHours.tolerance) h: \(differences.count)",
      ]
      + spread.lines
      + differences.map { difference in
        "\(difference.cell.day)  client \(difference.cell.client)  calculated \(Self.hours(difference.calculated))  "
          + "expected \(Self.hours(difference.expected))"
      }
    return lines.map { $0 + "\n" }.joined()
  }

  private static func text(_ found: OpenRuns) -> String {
    "\(found.prompts), in \(found.runs) runs counted with \(hours(found.hours))"
  }

  static func hours(_ hours: Double) -> String { String(format: "%.2f h", hours) }
}

extension TimeRange {
  var hours: Double { Double(end - start) / 3_600_000 }
}
