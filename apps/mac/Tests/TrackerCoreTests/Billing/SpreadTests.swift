import Foundation
import Testing
import TrackerCore

/// A client's day is rounded once and spread over its projects. The figures were calculated by hand.
@Suite struct SpreadTests {
  /// What a row shows, as text.
  private func shown(_ line: ReportLine) -> [String] {
    line.rows.map { row in
      "\(line.projectID ?? "-") \(row.kind) \(row.hours) \(row.rate.map { "\($0.perHour)" } ?? "-") "
        + (row.amount.map { "\($0.amount)" } ?? "-")
    }
  }

  private func time(_ parts: [(ClockCategory, String?, Int)]) -> [ClockSegment] {
    var time = SampleTime()
    for (category, project, seconds) in parts {
      time.add(category, seconds: seconds, shares: SampleTime.whole(project))
    }
    return time.segments
  }

  /// The day has 60000 ms, up to 15 min: 25 hundredths. 8571 ms are 3.571 of them and 8572 ms are 3.572. Seven times 3
  /// are 21, and the 4 left go to p2, p4 and p6, which lost most, and then to p1.
  @Test func anAgentMinuteOfSevenProjectsIsAQuarterOfAnHour() {
    let share = decimal("0." + String(repeating: "142857", count: 6) + "14")
    let shares = (1...7).map { number in
      ProjectShare(projectID: "p\(number)", share: number == 7 ? 1 - 6 * share : share, sessionIDs: [])
    }
    var time = SampleTime()
    time.add(.agent, seconds: 60, shares: shares)
    let lines = SampleBilling.lines(time.segments, terms(rate("100"), agentRate: rate("100")))
    #expect(
      lines.flatMap(shown) == [
        "p1 agent 0.04 100 4", "p2 agent 0.04 100 4", "p3 agent 0.03 100 3", "p4 agent 0.04 100 4",
        "p5 agent 0.03 100 3", "p6 agent 0.04 100 4", "p7 agent 0.03 100 3",
      ])
    #expect(Billing.totals(lines: lines).map(\.agentHours) == [decimal("0.25")])
    #expect(Billing.totals(lines: lines).map(\.amounts) == [[money("25")]])
  }

  private static let threeLines: [(ClockCategory, String?, Int)] = [
    (.attention, nil, 3000), (.attention, "app", 1200), (.agent, "app", 1800), (.agent, "website", 720),
  ]

  /// 112 min go up to 2 h, and the 70 of attention to 1.25 h, spread 50 to 20: 89.29 and 35.71 hundredths. The other
  /// 0.75 h are spread 30 to 12: 53.57 and 21.43. The hundredth left goes to the app both times.
  @Test func aDayWithThreeLinesAndSeparateRows() {
    let lines = SampleBilling.lines(time(Self.threeLines), terms(rate("100"), agentRate: rate("40")))
    #expect(
      lines.flatMap(shown) == [
        "- attention 0.89 100 89", "app attention 0.36 100 36", "app agent 0.54 40 21.6", "website agent 0.21 40 8.4",
      ])
    #expect(
      Billing.totals(lines: lines) == [
        ClientTotal(
          clientID: "client-a", attentionHours: decimal("1.25"), agentHours: decimal("0.75"),
          estimatedAttentionSeconds: 0, estimatedAgentSeconds: 0,
          rows: [
            TotalRow(kind: .attention, hours: decimal("1.25"), amounts: [money("125")]),
            TotalRow(kind: .agent, hours: decimal("0.75"), amounts: [money("30")]),
          ], amounts: [money("155")])
      ])
  }

  @Test func aDayWithThreeLinesAndMergedRows() {
    let lines = SampleBilling.lines(
      time(Self.threeLines), terms(rate("100"), agentRate: rate("40"), agentGrouping: .merged))
    #expect(
      lines.flatMap(shown) == ["- merged 0.89 - 89", "app merged 0.9 - 57.6", "website merged 0.21 - 8.4"])
    #expect(Billing.totals(lines: lines).map(\.amounts) == [[money("155")]])
  }

  /// 72 min go up to 75, and so do the 70 of attention.
  @Test func attentionCanFillTheDaySoThatAgentTimeShowsNoRow() {
    let lines = SampleBilling.lines(time([(.attention, nil, 4200), (.agent, "app", 120)]), terms(rate("100")))
    #expect(lines.map(\.attentionHours) == [decimal("1.25"), 0])
    #expect(lines.map(\.agentHours) == [0, 0])
    #expect(lines.map(\.rows.count) == [1, 0])
    #expect(lines.map(\.agentSeconds) == [0, 120])
  }

  /// 49 min go to 45. Each project on its own would have gone to none.
  @Test func smallPartsAreRoundedTogether() {
    let parts = (1...7).map { (ClockCategory.agent, String?.some("p\($0)"), 420) }
    let lines = SampleBilling.lines(time(parts), terms(roundingMode: .nearest))
    #expect(lines.reduce(0) { $0 + $1.agentHours } == decimal("0.75"))
  }

  /// 0.25 h for two are 12.5 hundredths each.
  @Test func ofEqualLinesTheFirstInAReportGetsWhatIsLeft() {
    for projects in [[nil, "app"], ["app", nil], ["website", "app"], ["app", "website"]] {
      for category in [ClockCategory.attention, .agent] {
        let segments = time(projects.map { (category, $0, 60) })
        for given in [segments, segments.reversed()] {
          let lines = SampleBilling.lines(given)
          #expect(lines.map { $0.attentionHours + $0.agentHours } == [decimal("0.13"), decimal("0.12")])
        }
      }
    }
  }

  /// 30 projects of 10 s are 5 min, up to 25 hundredths of an hour.
  @Test func aLineThatGetsNoHoursKeepsItsTimeAndItsSegments() {
    let parts = (10..<40).map { (ClockCategory.agent, String?.some("p\($0)"), 10) }
    let lines = SampleBilling.lines(time(parts), terms(rate("100")))
    #expect(lines.map(\.agentHours) == Array(repeating: decimal("0.01"), count: 25) + Array(repeating: 0, count: 5))
    #expect(lines.map(\.rows.count) == Array(repeating: 1, count: 25) + Array(repeating: 0, count: 5))
    #expect(lines.allSatisfy { $0.agentSeconds == 10 && $0.segments.count == 1 })
  }

  /// Attention of 60 s goes up to 0.25 h, and the total of 16 min to 0.5 h.
  @Test func aLineWithoutTimeInACategoryHasNoHoursInIt() {
    let lines = SampleBilling.lines(time([(.attention, nil, 60), (.agent, "app", 450), (.agent, "website", 450)]))
    #expect(lines.map(\.attentionHours) == [decimal("0.25"), 0, 0])
    #expect(lines.map(\.agentHours) == [0, decimal("0.13"), decimal("0.12")])
  }
}
