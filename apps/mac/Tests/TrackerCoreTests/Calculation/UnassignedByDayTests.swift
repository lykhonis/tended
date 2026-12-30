import Testing

@testable import TrackerCore

@Suite struct UnassignedByDayTests {
  private let zones = ZoneHistory(changes: [])

  private func range(_ start: Moment, _ end: Moment) -> TimeRange {
    TimeRange(start: start.milliseconds, end: end.milliseconds)
  }

  private func day(_ moment: Moment) -> LocalDay {
    zones.day(at: moment.milliseconds)
  }

  private func byDay(own: [TimeRange] = [], agent: [TimeRange] = []) -> [LocalDay: DayTime] {
    var days = LocalDayLookup(zones: zones)
    return UnassignedTime.byDay(own: own, agent: agent, days: &days)
  }

  @Test func touchingRunsAreOneRange() {
    let result = byDay(agent: [range("10:00", "10:10"), range("10:10", "10:20")])
    #expect(result.count == 1)
    #expect(result[day("10:00")]?.agent == [range("10:00", "10:20")])
    #expect(result[day("10:00")]?.time == UnassignedTime(attentionSeconds: 0, agentSeconds: 1200))
  }

  @Test func overlappingRunsAreOneRange() {
    let result = byDay(agent: [range("10:00", "10:20"), range("10:10", "10:30")])
    #expect(result[day("10:00")]?.agent == [range("10:00", "10:30")])
    #expect(result[day("10:00")]?.time == UnassignedTime(attentionSeconds: 0, agentSeconds: 1800))
  }

  @Test func aRunOverMidnightIsOneRangeOnEachDay() {
    let result = byDay(agent: [range("01-05 23:50", "01-06 00:10")])
    #expect(result.count == 2)
    #expect(result[day("01-05 23:50")]?.agent == [range("01-05 23:50", "01-06 00:00")])
    #expect(result[day("01-06 00:10")]?.agent == [range("01-06 00:00", "01-06 00:10")])
    #expect(result[day("01-05 23:50")]?.time == UnassignedTime(attentionSeconds: 0, agentSeconds: 600))
    #expect(result[day("01-06 00:10")]?.time == UnassignedTime(attentionSeconds: 0, agentSeconds: 600))
  }

  @Test func everyMillisecondCountsWhereAFullSecondIsReached() {
    let first = range("10:00", "10:01")
    let end: Moment = "10:06"
    let full = [first, range("10:05", end)]
    let short = [first, range("10:05", Moment(milliseconds: end.milliseconds - 1))]
    #expect(
      byDay(own: full, agent: full)[day("10:00")]?.time == UnassignedTime(attentionSeconds: 120, agentSeconds: 120))
    #expect(
      byDay(own: short, agent: short)[day("10:00")]?.time == UnassignedTime(attentionSeconds: 119, agentSeconds: 119))
  }

  @Test func aDayWithLessThanASecondIsInTheAnswerWithNoSeconds() {
    let start: Moment = "10:00"
    let short = range(start, Moment(milliseconds: start.milliseconds + 500))
    let result = byDay(own: [short])
    #expect(result.count == 1)
    #expect(result[day("10:00")]?.own == [short])
    #expect(result[day("10:00")]?.time == UnassignedTime(attentionSeconds: 0, agentSeconds: 0))
  }
}
