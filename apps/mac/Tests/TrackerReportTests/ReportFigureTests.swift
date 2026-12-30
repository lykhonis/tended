import Foundation
import Testing
import TrackerCore
import TrackerReport
import TrackerTestSupport

/// Figures read back from the output against the fields they come from.
@Suite struct ReportFigureTests {
  private static let locales = ["en_US", "de_DE", "fr_FR", "de_CH", "en_IN", "en_150", "pt_CV"]
  private static let labels: [ReportRowKind: String] = [
    .attention: "Attention hours", .agent: "Agent hours", .merged: "Attention and agent hours",
  ]

  private func markdown(_ report: ReportInput, _ locale: String = "en_US") throws -> ParsedMarkdown {
    try ParsedMarkdown(ReportRenderer.render(report, format: .markdown(Locale(identifier: locale))))
  }

  private func csv(_ report: ReportInput) throws -> ParsedCSV {
    try ParsedCSV(ReportRenderer.render(report, format: .csv))
  }

  /// Lines of any size, with one or two rows, in one of two currencies.
  private func randomReport(_ generator: inout SeededGenerator) -> ReportInput {
    let price = { (generator: inout SeededGenerator) -> (Rate, Money) in
      let (currency, digits) = Bool.random(using: &generator) ? ("EUR", 2) : ("JPY", 0)
      let units = Decimal(Int64.random(in: 0...9_999_999_999_999, using: &generator))
      return (
        Rate(
          perHour: Decimal(Int64.random(in: 0...99_999_999, using: &generator)) / 10000, currency: currency),
        Money(amount: digits == 2 ? units / 100 : units, currency: currency)
      )
    }
    let isMerged = Bool.random(using: &generator)
    let lines = (1...Int.random(in: 1...6, using: &generator)).map { day in
      let kinds: [ReportRowKind] = isMerged ? [.merged] : [.attention, .agent]
      let rows = kinds.prefix(Int.random(in: 1...2, using: &generator)).map { kind in
        let (rate, amount) = price(&generator)
        return ReportRow(
          kind: kind, hours: Decimal(Int.random(in: 1...2400, using: &generator)) / 100, rate: rate, amount: amount)
      }
      return SampleReport.line(on: "2026-01-0\(day)", rows)
    }
    return SampleReport.report(lines)
  }

  @Test(arguments: UInt64(1)...60)
  func everyFigureReadsBack(seed: UInt64) throws {
    var generator = SeededGenerator(seed: seed)
    let report = randomReport(&generator)
    let total = try #require(report.total)
    let rows = report.lines.flatMap(\.rows)

    for identifier in Self.locales {
      let locale = Locale(identifier: identifier)
      let tables = try markdown(report, identifier).tables
      try #require(tables.count == 2)
      let shown = tables[0].dropFirst()
      #expect(shown.map { $0[2] } == rows.map { Self.labels[$0.kind] })
      #expect(shown.map { figure($0[3], in: locale) } == rows.map(\.hours))
      #expect(shown.map { figure($0[4], in: locale) } == rows.map(\.rate?.perHour))
      #expect(shown.map { figure($0[5], in: locale) } == rows.map(\.amount?.amount))
      for (cells, row) in zip(shown, rows) {
        #expect(cells[4].contains(row.rate?.currency ?? "none"))
        #expect(cells[5].contains(row.amount?.currency ?? "none"))
      }
      let totals = tables[1].dropFirst()
      let amounts = { (cell: String) in cell.components(separatedBy: " and ").map { figure($0, in: locale) } }
      #expect(totals.map { $0[0] } == total.rows.map { Self.labels[$0.kind] } + ["Total amount"])
      #expect(totals.map { figure($0[1], in: locale) } == total.rows.map(\.hours) + [nil])
      #expect(totals.map { amounts($0[2]) } == (total.rows.map(\.amounts) + [total.amounts]).map { $0.map(\.amount) })
    }

    let table = try csv(report)
    let lines = table.records("line")
    #expect(lines.map { $0["kind"] } == rows.map(\.kind.rawValue))
    #expect(lines.map { $0["hours"].flatMap { Decimal(string: $0) } } == rows.map(\.hours))
    #expect(lines.map { $0["rate"].flatMap { Decimal(string: $0) } } == rows.map(\.rate?.perHour))
    #expect(lines.map { $0["amount"].flatMap { Decimal(string: $0) } } == rows.map(\.amount?.amount))
    #expect(lines.map { $0["currency"] } == rows.map(\.amount?.currency))
    #expect(
      table.records("total_hours").map { [$0["kind"], $0["hours"].flatMap { Decimal(string: $0)?.description }] }
        == total.rows.map { [$0.kind.rawValue, $0.hours.description] })
    let paid =
      total.rows.flatMap { row in row.amounts.map { (row.kind.rawValue, $0) } } + total.amounts.map { ("", $0) }
    #expect(table.records("total_amount").map { $0["kind"] } == paid.map(\.0))
    #expect(table.records("total_amount").map { $0["currency"] } == paid.map(\.1.currency))
    #expect(table.records("total_amount").map { $0["amount"].flatMap { Decimal(string: $0) } } == paid.map(\.1.amount))
    #expect(table.records.count == rows.count + total.rows.count + paid.count)
  }

  /// Some locales have other separators for money than for numbers.
  @Test func hoursAndMoneyHaveOneFormInEveryLocale() {
    let report = SampleReport.report([
      SampleReport.line([row(.attention, "1234.5", rate("1234.5"), money("1234.5"))])
    ])
    for locale in Locale.availableIdentifiers.map(Locale.init(identifier:)) {
      let text = String(decoding: ReportRenderer.render(report, format: .markdown(locale)), as: UTF8.self)
      let cells =
        text.components(separatedBy: "\n").first { $0.contains("Attention hours") }?
        .components(separatedBy: " | ") ?? []
      #expect(cells.count == 6, "\(locale.identifier)")
      let money = "EUR\u{A0}\(cells.count == 6 ? cells[3] : "")"
      #expect(cells.suffix(2) == [money, "\(money) |"], "\(locale.identifier)")
    }
  }

  /// A minute at a rate, rounded to the nearest quarter of an hour.
  @Test func timeRoundedToZeroHasNoAmount() throws {
    let nothing = ReportLine(
      day: "2026-01-05", clientID: "client-a", projectID: nil, attentionSeconds: 60, attendedWaitSeconds: 0,
      agentSeconds: 0, estimatedAttentionSeconds: 0, estimatedAgentSeconds: 0, attentionHours: 0, agentHours: 0,
      attentionAmount: money("0"), agentAmount: money("0"), rows: [], sessionTitles: ["Short"], segments: [])
    let report = SampleReport.report([nothing])
    #expect(report.total?.amounts == [])
    #expect(try csv(report).header == ["record", "day", "project", "kind", "hours", "sessions"])
    #expect(try csv(report).records.isEmpty)
  }

  /// More digits than a floating-point number holds.
  @Test func aLongFigureKeepsEveryDigit() throws {
    let amount = "12345678901234567890.12"
    let report = SampleReport.report([
      SampleReport.line([row(.attention, "1", rate("98765432109876.5432"), money(amount))])
    ])
    let german = Locale(identifier: "de_DE")
    let cells = try markdown(report, "de_DE").table(0)[1]
    #expect(figure(cells[4], in: german) == decimal("98765432109876.5432"))
    #expect(cells[5] == "EUR\u{A0}12.345.678.901.234.567.890,12")
    #expect(try csv(report).records.first?["amount"] == amount)
    #expect(try csv(report).records.first?["rate"] == "98765432109876.5432")
  }

  /// It is not for a report to round an amount, even one with more decimals than its currency has.
  @Test(arguments: [("0.005", "EUR", "0.005"), ("7", "EUR", "7.00"), ("7", "JPY", "7"), ("7", "KWD", "7.000")])
  func anAmountIsNeverRounded(amount: String, currency: String, shown: String) throws {
    let report = SampleReport.report([
      SampleReport.line([row(.agent, "1", rate("1", currency), money(amount, currency))])
    ])
    #expect(try csv(report).records.first?["amount"] == shown)
    #expect(try markdown(report).table(0)[1][5] == "\(currency)\u{A0}\(shown)")
  }

  @Test(arguments: [
    ("0.1666666667", "0.17"), ("0.3333333333", "0.33"), ("0.0833333333", "0.08"), ("0.125", "0.13"), ("8", "8.00"),
  ])
  func hoursHaveTwoDecimals(hours: String, shown: String) throws {
    let report = SampleReport.report([SampleReport.line([row(.attention, hours)])])
    #expect(try markdown(report).table(0)[1][3] == shown)
    #expect(try csv(report).records.map { $0["hours"] } == [shown, shown])
  }

  @Test func aLineHasOneRowInTheOutputForEachOfItsRows() throws {
    let report = SampleReport.report([
      SampleReport.line(on: "2026-01-05", [row(.attention, "1"), row(.agent, "2")]),
      SampleReport.line(on: "2026-01-06", [row(.agent, "3")]),
      SampleReport.line(on: "2026-01-07", [], titles: ["Too short to count"]),
    ])
    #expect(try markdown(report).table(0).dropFirst().map { $0[3] } == ["1.00", "2.00", "3.00"])
    #expect(try markdown(report).listItems == [])
    #expect(try csv(report).records("line").map { $0["hours"] } == ["1.00", "2.00", "3.00"])
  }

  @Test func withoutARateNothingTellsOfMoney() throws {
    let report = SampleReport.report([SampleReport.line([row(.attention, "1"), row(.agent, "2")])])
    let parsed = try markdown(report)
    let tables = [try parsed.table(0), try parsed.table(1)]
    #expect(tables.map { $0[0] } == [["Day", "Project", "Time", "Hours"], ["Time", "Hours"]])
    #expect(tables[1].dropFirst().map { $0[0] } == ["Attention hours", "Agent hours"])
    #expect(try csv(report).header == ["record", "day", "project", "kind", "hours", "sessions"])
    #expect(try csv(report).records("total_amount").isEmpty)
  }

  /// The rate can start within the period.
  @Test func aRowWithoutARateBesideOneWithOne() throws {
    let report = SampleReport.report([
      SampleReport.line(on: "2026-01-05", [row(.attention, "1")]),
      SampleReport.line(on: "2026-01-06", [row(.attention, "1", rate("0"), money("0"))]),
    ])
    #expect(
      try markdown(report).table(0).dropFirst().map { $0[4...] } == [["—", "—"], ["EUR\u{A0}0.00", "EUR\u{A0}0.00"]])
    #expect(try csv(report).records("line").map { $0["amount"] } == ["", "0.00"])
  }

  @Test func aPeriodWithoutTime() throws {
    let report = SampleReport.report([])
    let parsed = try markdown(report)
    #expect(parsed.tables.isEmpty)
    #expect(parsed.headings == ["Client A"])
    let text = String(
      decoding: ReportRenderer.render(report, format: .markdown(Locale(identifier: "en_US"))), as: UTF8.self)
    #expect(text == "# Client A\n\nPeriod: Jan 5, 2026 to Jan 5, 2026\n\nNo time in this period.\n")
    #expect(try csv(report).header == ["record", "day", "project", "kind", "hours", "sessions"])
    #expect(try csv(report).records.isEmpty)
  }

  @Test(
    arguments: [
      (1, 0, 0, 0, [.unassigned]), (0, 1, 0, 0, [.unassigned]), (0, 0, 1, 0, [.estimated]), (0, 0, 0, 1, [.estimated]),
      (3661, 0, 0, 7200, [.unassigned, .estimated]), (0, 0, 0, 0, []),
    ] as [(Int, Int, Int, Int, [ReportWarning.Subject])])
  func aWarningKeepsAttentionAndAgentApart(
    attention: Int, agent: Int, estimatedAttention: Int, estimatedAgent: Int, subjects: [ReportWarning.Subject]
  ) {
    let line = SampleReport.line(
      [row(.attention, "1")], estimatedAttention: estimatedAttention, estimatedAgent: estimatedAgent)
    let warnings = SampleReport.report(
      [line], unassigned: UnassignedTime(attentionSeconds: attention, agentSeconds: agent)
    ).warnings
    #expect(warnings.map(\.subject) == subjects)
    for warning in warnings {
      let expected =
        warning.subject == .unassigned ? [attention, agent] : [estimatedAttention, estimatedAgent]
      #expect([warning.attentionSeconds, warning.agentSeconds] == expected)
    }
  }

  /// The owner sees them in the app. The figures are 3661, 93600, 4242 and 5353 s, in every form they could be shown in.
  @Test(arguments: [ReportFormat.csv, .markdown(Locale(identifier: "en_US")), .markdown(Locale(identifier: "de_DE"))])
  func theFileSaysNothingOfWhatIsForTheOwner(format: ReportFormat) {
    let rows = [row(.attention, "1", rate("80"), money("80")), row(.agent, "2", rate("80"), money("160"))]
    let report = SampleReport.report(
      [SampleReport.line(rows, estimatedAttention: 4242, estimatedAgent: 5353, titles: ["Shown"])],
      unassigned: UnassignedTime(attentionSeconds: 3661, agentSeconds: 93_600),
      withheld: ["Left out", "Other work"])
    #expect(report.warnings.map(\.subject) == [.unassigned, .estimated])
    let file = ReportRenderer.render(report, format: format)
    #expect(
      file == ReportRenderer.render(SampleReport.report([SampleReport.line(rows, titles: ["Shown"])]), format: format))
    let text = String(decoding: file, as: UTF8.self)
    #expect(text.contains("Shown"))
    for hidden in [
      "Warning", "nassigned", "stimated", "seconds", "3661", "93600", "4242", "5353", "1:01:01", "26:00:00", "1:10:42",
      "1:29:13", "Left out", "Other work",
    ] {
      #expect(!text.contains(hidden), "\(hidden)")
    }
  }

  @Test(arguments: [ReportFormat.csv, .markdown(Locale(identifier: "en_US"))])
  func whatALineWasBuiltFromIsNotShown(format: ReportFormat) {
    let text = String(decoding: ReportRenderer.render(SampleReport.twoWeeks, format: format), as: UTF8.self)
    for hidden in ["secret", "client-a", "17676", "86111", "86222", "86333", "23:5", "Withheld"] {
      #expect(!text.contains(hidden), "\(hidden)")
    }
  }
}
