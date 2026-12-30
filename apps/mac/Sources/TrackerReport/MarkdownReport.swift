import Foundation
import TrackerCore

/// A report for a reader. Its words are English in every locale.
struct MarkdownReport {
  private let report: ReportInput
  private let figures: FigureText

  init(_ report: ReportInput, locale: Locale) {
    self.report = report
    figures = FigureText(locale: locale)
  }

  var text: String {
    let shown = report.lines.contains { !$0.rows.isEmpty } ? [lines] + total + sessions : ["No time in this period."]
    return (heading + shown + warning).joined(separator: "\n\n") + "\n"
  }

  private var heading: [String] {
    [
      "# \(MarkdownText.text(report.clientName))",
      "Period: \(figures.day(report.startDay)) to \(figures.day(report.endDay))",
    ]
  }

  private var lines: String {
    MarkdownText.table(
      ["Day", "Project", "Time", "Hours"] + (report.isPriced ? ["Rate per hour", "Amount"] : []), firstFigure: 3,
      report.lines.flatMap { line in
        line.rows.map { row in
          let price = [
            row.rate.map { figures.money($0.perHour, currency: $0.currency) }, row.amount.map(amount),
          ].map { $0 ?? MarkdownText.none }
          return [
            figures.day(line.day), report.projectName(of: line).map(MarkdownText.text) ?? MarkdownText.none,
            Self.label(row.kind), figures.hours(row.hours),
          ] + (report.isPriced ? price : [])
        }
      })
  }

  private var total: [String] {
    guard let total = report.total else { return [] }
    let rows = total.rows.map { row in
      [Self.label(row.kind), figures.hours(row.hours)] + (report.isPriced ? [amounts(row.amounts)] : [])
    }
    return [
      "## Total",
      MarkdownText.table(
        ["Time", "Hours"] + (report.isPriced ? ["Amount"] : []), firstFigure: 1,
        rows + (report.isPriced ? [["Total amount", "", amounts(total.amounts)]] : [])),
    ]
  }

  private var sessions: [String] {
    let titled = report.lines.filter { !$0.rows.isEmpty && !$0.sessionTitles.isEmpty }
    guard !titled.isEmpty else { return [] }
    return ["## Sessions"]
      + titled.flatMap { line in
        let project = report.projectName(of: line).map { ", \(MarkdownText.text($0))" } ?? ""
        return [
          "### \(figures.day(line.day))\(project)",
          line.sessionTitles.map { "- \(MarkdownText.text($0))" }.joined(separator: "\n"),
        ]
      }
  }

  private var warning: [String] {
    guard !report.warnings.isEmpty else { return [] }
    return [
      "## Warning",
      MarkdownText.table(
        ["Time", "Attention (h:mm:ss)", "Agent (h:mm:ss)"], firstFigure: 1,
        report.warnings.map { warning in
          [
            Self.label(warning.subject), figures.duration(seconds: warning.attentionSeconds),
            figures.duration(seconds: warning.agentSeconds),
          ]
        }),
    ]
  }

  private func amount(_ money: Money) -> String { figures.money(money.amount, currency: money.currency) }

  /// Amounts of two currencies stand beside each other.
  private func amounts(_ amounts: [Money]) -> String {
    amounts.isEmpty ? MarkdownText.none : amounts.map(amount).joined(separator: " and ")
  }

  private static func label(_ kind: ReportRowKind) -> String {
    switch kind {
    case .attention: "Attention hours"
    case .agent: "Agent hours"
    case .merged: "Attention and agent hours"
    }
  }

  private static func label(_ subject: ReportWarning.Subject) -> String {
    switch subject {
    case .unassigned: "Not assigned to any client, not in this report"
    case .estimated: "Estimated, in this report"
    }
  }
}
