import Foundation
import TrackerCore

/// A report for a spreadsheet: one table, in which the first column says what each record is.
struct CSVReport {
  private enum Column: String, CaseIterable {
    case record = "record"
    case day = "day"
    case project = "project"
    case kind = "kind"
    case hours = "hours"
    case rate = "rate"
    case currency = "currency"
    case amount = "amount"
    case seconds = "seconds"
    case sessions = "sessions"
  }

  /// A point for the decimals and no grouping.
  private static let figures = FigureText(locale: Locale(identifier: "en_US_POSIX"))

  private let report: ReportInput

  init(_ report: ReportInput) {
    self.report = report
  }

  var text: String {
    let columns = Column.allCases.filter { column in
      switch column {
      case .rate, .currency, .amount: report.isPriced
      case .seconds: !report.warnings.isEmpty
      case .record, .day, .project, .kind, .hours, .sessions: true
      }
    }
    let records = lines + total + warnings
    return CSVText.table([columns.map(\.rawValue)] + records.map { record in columns.map { record[$0] ?? "" } })
  }

  private var lines: [[Column: String]] {
    report.lines.flatMap { line in
      let titles = line.sessionTitles.map(PlainText.line).joined(separator: " | ")
      return line.rows.map { row in
        var record: [Column: String] = [
          .record: "line", .day: line.day, .kind: row.kind.rawValue, .hours: Self.figures.hours(row.hours),
          .sessions: CSVText.text(titles),
        ]
        record[.project] = report.projectName(of: line).map(CSVText.text)
        record[.rate] = row.rate.map { Self.figures.price($0.perHour, currency: $0.currency) }
        record[.currency] = row.amount?.currency ?? row.rate?.currency
        record[.amount] = row.amount.map { Self.figures.price($0.amount, currency: $0.currency) }
        return record
      }
    }
  }

  private var total: [[Column: String]] {
    guard let total = report.total else { return [] }
    return total.rows.flatMap { row in
      [[.record: "total_hours", .kind: row.kind.rawValue, .hours: Self.figures.hours(row.hours)]]
        + row.amounts.map { amount($0, of: row.kind.rawValue) }
    } + (report.isPriced ? total.amounts.map { amount($0, of: "") } : [])
  }

  /// Without a kind, the amount of all hours.
  private func amount(_ money: Money, of kind: String) -> [Column: String] {
    [
      .record: "total_amount", .kind: kind, .currency: money.currency,
      .amount: Self.figures.price(money.amount, currency: money.currency),
    ]
  }

  private var warnings: [[Column: String]] {
    report.warnings.flatMap { warning in
      [(ReportRowKind.attention, warning.attentionSeconds), (.agent, warning.agentSeconds)].map { kind, seconds in
        [.record: warning.subject.rawValue, .kind: kind.rawValue, .seconds: String(seconds)]
      }
    }
  }
}
