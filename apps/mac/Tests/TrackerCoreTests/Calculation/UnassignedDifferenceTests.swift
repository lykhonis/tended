import Testing

@testable import TrackerCore

@Suite struct UnassignedDifferenceTests {
  private func time(_ own: Int, _ agent: Int) -> UnassignedTime {
    UnassignedTime(attentionSeconds: own, agentSeconds: agent)
  }

  private func day(_ day: LocalDay, _ own: Int, _ agent: Int) -> UnassignedDay {
    UnassignedDay(day: day, time: time(own, agent))
  }

  @Test func onlyTheDaysThatDifferAreListedInTheirOrder() {
    let before = [day("2026-01-03", 60, 0), day("2026-01-05", 300, 30), day("2026-01-07", 10, 0)]
    let after = [day("2026-01-03", 60, 0), day("2026-01-05", 120, 0), day("2026-01-07", 10, 0)]
    #expect(
      UnassignedDay.differences(before: before, after: after)
        == [UnassignedDifference(day: "2026-01-05", before: time(300, 30), after: time(120, 0))])
  }

  @Test func aDayInOneListOnlyHasNoTimeInTheOther() {
    let differences = UnassignedDay.differences(
      before: [day("2026-01-09", 50, 5)], after: [day("2026-01-02", 20, 0)])
    #expect(
      differences == [
        UnassignedDifference(day: "2026-01-02", before: time(0, 0), after: time(20, 0)),
        UnassignedDifference(day: "2026-01-09", before: time(50, 5), after: time(0, 0)),
      ])
  }

  @Test func theSameDaysHaveNoDifference() {
    let days = [day("2026-01-03", 60, 0), day("2026-01-04", 0, 15)]
    #expect(UnassignedDay.differences(before: days, after: days.reversed()).isEmpty)
  }

  @Test func theTimeOfTheDaysIsAddedForEachSide() {
    let differences = [
      UnassignedDifference(day: "2026-01-02", before: time(100, 10), after: time(40, 0)),
      UnassignedDifference(day: "2026-01-04", before: time(5, 1), after: time(0, 0)),
    ]
    #expect(differences.before == time(105, 11) && differences.after == time(40, 0))
  }
}
