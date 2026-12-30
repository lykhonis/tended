import Foundation
import Testing
import TrackerCore

@Suite struct TotalsTests {
  private func row(_ kind: ReportRowKind, _ hours: String, _ amount: Money?) -> ReportRow {
    ReportRow(kind: kind, hours: decimal(hours), rate: nil, amount: amount)
  }

  @Test func hoursAmountsAndRowsAreAddedKindByKind() {
    let lines = [
      SampleBilling.line(
        attention: "0.25", agent: "0.5", attentionAmount: money("25.03"), agentAmount: money("20.02"),
        rows: [row(.attention, "0.25", money("25.03")), row(.agent, "0.5", money("20.02"))],
        estimatedAttention: 10, estimatedAgent: 100),
      SampleBilling.line(
        project: "app", attention: "1.75", agent: "0", attentionAmount: money("175.22"), agentAmount: money("0"),
        rows: [row(.attention, "1.75", money("175.22"))], estimatedAttention: 20, estimatedAgent: 200),
      SampleBilling.line(
        day: "2026-01-06", attention: "1", agent: "1", attentionAmount: money("100.12"), agentAmount: money("40.05"),
        rows: [row(.merged, "2", money("140.17"))]),
    ]
    // Attention 0.25 + 1.75 + 1 = 3 h. Agent 0.5 + 0 + 1 = 1.5 h.
    // Amounts 25.03 + 20.02 + 175.22 + 0 + 100.12 + 40.05 = 360.44.
    #expect(
      Billing.totals(lines: lines.reversed()) == [
        ClientTotal(
          clientID: "client-a", attentionHours: 3, agentHours: decimal("1.5"), estimatedAttentionSeconds: 30,
          estimatedAgentSeconds: 300,
          rows: [
            TotalRow(kind: .attention, hours: 2, amounts: [money("200.25")]),
            TotalRow(kind: .agent, hours: decimal("0.5"), amounts: [money("20.02")]),
            TotalRow(kind: .merged, hours: 2, amounts: [money("140.17")]),
          ], amounts: [money("360.44")])
      ])
  }

  @Test func twoCurrenciesAreTwoAmountsOrderedByCode() {
    let lines = [
      SampleBilling.line(
        day: "2026-01-06", attention: "1", attentionAmount: money("110", "USD"), agentAmount: money("0", "USD"),
        rows: [row(.attention, "1", money("110", "USD"))]),
      SampleBilling.line(
        attention: "1", attentionAmount: money("100"), agentAmount: money("0"),
        rows: [row(.attention, "1", money("100"))]),
    ]
    let total = Billing.totals(lines: lines).first
    #expect(total?.amounts == [money("100"), money("110", "USD")])
    #expect(total?.rows == [TotalRow(kind: .attention, hours: 2, amounts: [money("100"), money("110", "USD")])])
  }

  /// A few seconds in the other currency are no hours, so no row has it.
  @Test func aLineWithoutRowsAddsNoAmount() {
    let lines = [
      SampleBilling.line(attention: "1", attentionAmount: money("100"), rows: [row(.attention, "1", money("100"))]),
      SampleBilling.line(day: "2026-01-06", attentionAmount: money("0", "USD"), agentAmount: money("0", "USD")),
    ]
    #expect(Billing.totals(lines: lines).map(\.amounts) == [[money("100")]])
  }

  @Test func withoutARateThereIsNoAmount() {
    let line = SampleBilling.line(attention: "1", rows: [row(.attention, "1", nil)])
    let total = Billing.totals(lines: [line]).first
    #expect(total?.amounts == [])
    #expect(total?.rows == [TotalRow(kind: .attention, hours: 1, amounts: [])])
  }

  @Test func eachClientHasItsOwnTotal() {
    let lines = ["client-b", "client-a", "client-b"].map { SampleBilling.line(client: $0, attention: "1") }
    let totals = Billing.totals(lines: lines)
    #expect(totals.map(\.clientID) == ["client-a", "client-b"])
    #expect(totals.map(\.attentionHours) == [1, 2])
    #expect(Billing.totals(lines: []).isEmpty)
  }
}
