import Testing
import TrackerCore

@Suite struct CoverageTests {
  private let now: Moment = "18:00"

  private func stretch(_ start: Moment, _ end: Moment) -> TimeRange {
    TimeRange(start: start.milliseconds, end: end.milliseconds)
  }

  private func coverage(_ runs: [AppRun]) -> [TimeRange] {
    Facts.coverage(appRuns: runs, now: now.milliseconds)
  }

  @Test func aStoppedRunEndsAtItsStop() {
    #expect(coverage([DayBuilder.run(from: "09:00", alive: "11:59", stopped: "12:00")]) == [stretch("09:00", "12:00")])
    #expect(coverage([DayBuilder.run(from: "09:00", alive: "17:58", stopped: "17:59")]) == [stretch("09:00", "17:59")])
  }

  @Test func aRunWithoutAStopEndsAtItsLastSignOfLife() {
    #expect(coverage([DayBuilder.run(from: "09:00", alive: "12:00")]) == [stretch("09:00", "12:00")])
    #expect(coverage([DayBuilder.run(from: "09:00", alive: "17:57:29")]) == [stretch("09:00", "17:57:29")])
  }

  @Test func aRunWithARecentSignOfLifeIsStillRunning() {
    #expect(SignOfLife.timeoutSeconds == 150)
    #expect(coverage([DayBuilder.run(from: "09:00", alive: "17:57:30")]) == [stretch("09:00", "18:00")])
    #expect(coverage([DayBuilder.run(from: "09:00", alive: "18:00")]) == [stretch("09:00", "18:00")])
  }

  @Test func aRunThatALaterOneFollowsIsNotRunningAnyMore() {
    let crashed = DayBuilder.run(from: "09:00", alive: "17:58")
    let restarted = DayBuilder.run(from: "17:59", alive: "17:59")
    let expected = [stretch("09:00", "17:58"), stretch("17:59", "18:00")]
    #expect(coverage([crashed, restarted]) == expected)
    #expect(coverage([restarted, crashed]) == expected)
  }

  @Test func runsThatTouchStayTwoStretches() {
    let first = DayBuilder.run(from: "09:00", stopped: "10:00")
    let second = DayBuilder.run(from: "10:00", stopped: "11:00")
    #expect(coverage([second, first]) == [stretch("09:00", "10:00"), stretch("10:00", "11:00")])
  }

  @Test func aRunWithoutLengthGivesNoStretch() {
    #expect(coverage([DayBuilder.run(from: "09:00", stopped: "09:00")]).isEmpty)
    #expect(coverage([DayBuilder.run(from: "19:00", alive: "19:00")]).isEmpty)
    #expect(coverage([]).isEmpty)
  }
}
