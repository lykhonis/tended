import Testing
import TrackerCore

@Suite struct DifferencesTests {
  private let same = SampleBilling.line(attention: "1")
  private let changed = SampleBilling.line(project: "app", attention: "1")
  private let changedAfter = SampleBilling.line(project: "app", attention: "1.25")
  private let gone = SampleBilling.line(client: "client-b", attention: "1")
  private let new = SampleBilling.line(day: "2026-01-04", client: "client-b", attention: "1")

  private func difference(_ before: ReportLine?, _ after: ReportLine?) -> LineDifference? {
    (before ?? after).map {
      LineDifference(day: $0.day, clientID: $0.clientID, projectID: $0.projectID, before: before, after: after)
    }
  }

  @Test func exactlyTheLinesThatDifferAreListedInTheirOrder() {
    let differences = Billing.differences(before: [gone, changed, same], after: [same, changedAfter, new])
    #expect(
      differences
        == [difference(nil, new), difference(changed, changedAfter), difference(gone, nil)].compactMap(\.self))
  }

  @Test func equalLinesDifferInNothing() {
    #expect(Billing.differences(before: [same, changed], after: [changed, same]).isEmpty)
    #expect(Billing.differences(before: [], after: []).isEmpty)
  }

  /// The hours can stay the same while the price changes.
  @Test func anAmountAloneIsADifference() {
    let before = SampleBilling.line(attention: "1", attentionAmount: money("100"))
    let after = SampleBilling.line(attention: "1", attentionAmount: money("100", "USD"))
    #expect(Billing.differences(before: [before], after: [after]) == [difference(before, after)].compactMap(\.self))
  }

  /// An import that replaces live facts gives the same time on other evidence.
  @Test func otherEvidenceAloneIsNoDifference() {
    let live = SampleBilling.line(attention: "1", segments: segments("live-1"))
    let imported = SampleBilling.line(attention: "1", segments: segments("imp-1"))
    #expect(live != imported)
    #expect(Billing.differences(before: [live], after: [imported]).isEmpty)
  }

  @Test func everythingALineSaysIsCompared() {
    let line = SampleBilling.line(attention: "1")
    let row = ReportRow(kind: .attention, hours: 1, rate: nil, amount: nil)
    let others = [
      SampleBilling.line(attention: "2"), SampleBilling.line(attention: "1", agent: "1"),
      SampleBilling.line(attention: "1", agentAmount: money("1")), SampleBilling.line(attention: "1", rows: [row]),
      SampleBilling.line(attention: "1", estimatedAttention: 1), SampleBilling.line(attention: "1", estimatedAgent: 1),
      SampleBilling.line(attention: "1", titles: ["Price list"]),
    ]
    for other in others {
      #expect(Billing.differences(before: [line], after: [other]) == [difference(line, other)].compactMap(\.self))
    }
  }

  /// The lines are given as they are, with their evidence.
  @Test func aDifferenceHoldsTheWholeLines() {
    let before = SampleBilling.line(attention: "1", segments: segments("live-1"))
    let after = SampleBilling.line(attention: "2", segments: segments("imp-1"))
    #expect(Billing.differences(before: [before], after: [after]) == [difference(before, after)].compactMap(\.self))
  }

  private func segments(_ fact: String) -> [ClockSegment] {
    var time = SampleTime()
    time.add(.attention, seconds: 3600, evidence: [fact])
    return time.segments
  }
}
