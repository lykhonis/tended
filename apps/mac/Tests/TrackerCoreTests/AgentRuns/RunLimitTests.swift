import Testing
import TrackerCore

@Suite struct RunLimitTests {
  @Test func aRunKeepsTheStartOfItsRunningTime() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "15:00")
    day.agentRun("ses-a", from: "15:00", until: "16:00")
    #expect(day.agentRuns().map(\.range) == [stretch("10:00", "12:00"), stretch("15:00", "16:00")])
  }

  @Test func onlyRunningTimeCountsTowardsTheLimit() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "20:00")
    day.wait("ses-a", from: "10:30", until: "12:00")
    day.sleep(from: "13:00", until: "15:00")
    #expect(
      day.agentRuns().map(\.range) == [
        stretch("10:00", "10:30"), stretch("12:00", "13:00"), stretch("15:00", "15:30"),
      ])
  }

  @Test func timeBeforeTheRangeCountsTowardsTheLimit() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "15:00")
    #expect(day.agentRuns(from: "11:30").map(\.range) == [stretch("11:30", "12:00")])
  }

  @Test(arguments: [(3600, 60), (60, 3600)])
  func theLocalDayOfTheStartDecidesTheLimit(first: Int, second: Int) {
    var day = SampleRules.day()
    day.config = ConfigHistory(versions: [
      version(1, document(settings: .limitingRuns(to: first)), from: "2026-01-01"),
      version(2, document(settings: .limitingRuns(to: second)), from: "2026-01-07"),
    ])
    // In Tokyo the seventh starts at 15:00 GMT on the sixth.
    day.add(.timezoneChanged(identifier: "Asia/Tokyo"), from: .presence, at: "00:00")
    day.agentRun("ses-a", from: "01-06 14:59", until: "01-06 20:00")
    day.agentRun("ses-b", from: "01-06 15:00", until: "01-06 20:00")
    let seconds = day.agentRuns().map { ($0.range.end - $0.range.start) / 1000 }
    #expect(seconds == [Int64(first), Int64(second)])
  }
}
