import Foundation
import Testing
import TrackerCore

/// Attention of 50 min and agent time of 70 min: 1 h and, of the total of 2 h, 1 h.
@Suite struct ReportRowTests {
  private let time = SampleTime.time(attention: 3000, agent: 4200)

  private func line(_ time: [ClockSegment], _ terms: BillingTerms) throws -> ReportLine {
    let lines = SampleBilling.lines(time, terms)
    try #require(lines.count == 1)
    return lines[0]
  }

  /// 1.25 h at 100.1234 are 125.15425.
  @Test(arguments: [("EUR", "125.15"), ("JPY", "125"), ("KWD", "125.154")])
  func anAmountHasTheDecimalsOfItsCurrency(currency: String, expected: String) throws {
    let line = try line(SampleTime.time(attention: 4500), terms(rate("100.1234", currency)))
    #expect(line.attentionHours == decimal("1.25"))
    #expect(line.attentionAmount == money(expected, currency))
  }

  /// 8 h at 100.1234 are 800.9872. At a rate rounded to 100.12 they would be 800.96.
  @Test func theRateIsNotRounded() throws {
    var time = SampleTime()
    time.add(.agent, seconds: 8 * 3600)
    let line = try line(time.segments, terms(rate("100.1234")))
    #expect(line.agentAmount == money("800.99"))
    #expect(line.rows.map(\.rate) == [rate("100.1234")])
  }

  /// 0.25 h at 0.10 are 0.025, a half that goes up. As a floating-point number it would go to 0.02.
  @Test(arguments: [("0.1", "0.03"), ("0.02", "0.01"), ("0.0199", "0"), ("4.02", "1.01"), ("0", "0")])
  func halvesGoUp(perHour: String, expected: String) throws {
    let line = try line(SampleTime.time(attention: 900), terms(rate(perHour)))
    #expect(line.attentionAmount == money(expected))
  }

  @Test func separateRowsHaveTheirOwnHoursRateAndAmount() throws {
    let line = try line(time, terms(rate("90.5"), agentRate: rate("45.25")))
    #expect(
      line.rows == [
        ReportRow(kind: .attention, hours: 1, rate: rate("90.5"), amount: money("90.5")),
        ReportRow(kind: .agent, hours: 1, rate: rate("45.25"), amount: money("45.25")),
      ])
  }

  @Test func withoutAnAgentRateTheRateOfTheClientApplies() throws {
    let line = try line(time, terms(rate("90.5")))
    #expect(line.rows.map(\.rate) == [rate("90.5"), rate("90.5")])
    #expect(line.agentAmount == money("90.5"))
  }

  @Test func mergedIsOneRowWithTheRateWhenBothAreEqual() throws {
    for agentRate in [nil, rate("90.50")] {
      let line = try line(time, terms(rate("90.5"), agentRate: agentRate, agentGrouping: .merged))
      #expect(line.rows == [ReportRow(kind: .merged, hours: 2, rate: rate("90.5"), amount: money("181"))])
      #expect(line.attentionHours == 1)
      #expect(line.agentHours == 1)
    }
  }

  @Test func mergedHasNoRateWhenTheTwoDiffer() throws {
    let line = try line(time, terms(rate("90.5"), agentRate: rate("45.25"), agentGrouping: .merged))
    #expect(line.rows == [ReportRow(kind: .merged, hours: 2, rate: nil, amount: money("135.75"))])
  }

  /// 108 s are 0.03 h and 144 s are 0.04 h. 0.03 × 99.50 = 2.985, a half that goes up, and 0.04 × 99.50 = 3.98.
  @Test(arguments: [(108, "0.03", "2.99"), (144, "0.04", "3.98")])
  func anAmountIsTheHoursShownTimesTheRate(seconds: Int, hours: String, amount: String) throws {
    let price = terms(rate("99.50"), roundingMode: RoundingMode.none)
    let attention = try line(SampleTime.time(attention: seconds), price)
    #expect(
      attention.rows
        == [ReportRow(kind: .attention, hours: decimal(hours), rate: rate("99.50"), amount: money(amount))])
    let agent = try line(SampleTime.time(agent: seconds), price)
    #expect(
      agent.rows == [ReportRow(kind: .agent, hours: decimal(hours), rate: rate("99.50"), amount: money(amount))])
  }

  /// 0.03 h each at 99.50 are 2.99 each and 5.98 together. 0.06 × 99.50 would be 5.97.
  @Test func bothGroupingsGiveTheSameAmount() throws {
    let time = SampleTime.time(attention: 108, agent: 108)
    let merged = try line(time, terms(rate("99.50"), agentGrouping: .merged, roundingMode: RoundingMode.none))
    #expect(
      merged.rows == [ReportRow(kind: .merged, hours: decimal("0.06"), rate: rate("99.50"), amount: money("5.98"))])
    let separate = try line(time, terms(rate("99.50"), roundingMode: RoundingMode.none))
    #expect(separate.rows.map(\.amount) == [money("2.99"), money("2.99")])
    #expect(Billing.totals(lines: [merged]).map(\.amounts) == [[money("5.98")]])
    #expect(Billing.totals(lines: [separate]).map(\.amounts) == [[money("5.98")]])
  }

  @Test func aRowWithoutHoursIsLeftOut() throws {
    let price = terms(rate("90.5"))
    #expect(try line(SampleTime.time(attention: 900), price).rows.map(\.kind) == [.attention])
    #expect(try line(SampleTime.time(agent: 900), price).rows.map(\.kind) == [.agent])
  }

  /// 5 min to the nearest quarter are none.
  @Test(arguments: [AgentGrouping.separate, .merged])
  func aLineThatIsRoundedToNothingHasNoRow(grouping: AgentGrouping) throws {
    let line = try line(
      SampleTime.time(agent: 300), terms(rate("90.5"), agentGrouping: grouping, roundingMode: .nearest))
    #expect(line.rows.isEmpty)
    #expect(line.agentSeconds == 300)
    #expect(line.agentAmount == money("0"))
  }

  @Test func withoutARateThereAreHoursAndNoAmount() throws {
    let separate = try line(time, .defaults)
    #expect(
      separate.rows == [
        ReportRow(kind: .attention, hours: 1, rate: nil, amount: nil),
        ReportRow(kind: .agent, hours: 1, rate: nil, amount: nil),
      ])
    #expect(separate.attentionAmount == nil)
    #expect(separate.agentAmount == nil)
    let merged = try line(time, terms(agentGrouping: .merged))
    #expect(merged.rows == [ReportRow(kind: .merged, hours: 2, rate: nil, amount: nil)])
  }

  /// The configuration refuses this. A line would otherwise show an amount for a part of its hours.
  @Test(arguments: [AgentGrouping.separate, .merged])
  func anAgentRateWithoutARateGivesNoAmount(grouping: AgentGrouping) throws {
    let line = try line(time, terms(agentRate: rate("45.25"), agentGrouping: grouping))
    #expect(line.rows.allSatisfy { $0.rate == nil && $0.amount == nil })
    #expect(line.agentAmount == nil)
  }

  /// The configuration refuses this too. Its smallest unit is not known, so nothing can be rounded to it.
  @Test func aCurrencyThatIsNotKnownGivesNoAmount() throws {
    let line = try line(time, terms(rate("90.5", "XQQ")))
    #expect(line.attentionAmount == nil)
    #expect(line.rows.map(\.amount) == [nil, nil])
  }

  /// The configuration has one currency for both rates. An amount of only one of them would look like the whole.
  @Test func twoCurrenciesAreNeverOneAmount() throws {
    let line = try line(time, terms(rate("90.5"), agentRate: rate("45.25", "USD"), agentGrouping: .merged))
    #expect(line.rows == [ReportRow(kind: .merged, hours: 2, rate: nil, amount: nil)])
  }
}
