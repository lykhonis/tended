import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct PauseHistoryTests {
  private func start(_ id: String, _ at: Int64) -> Observation {
    Observation(id: id, source: .manual, at: at, sessionID: nil, data: .pauseStarted)
  }

  private func end(_ id: String, _ at: Int64) -> Observation {
    Observation(id: id, source: .manual, at: at, sessionID: nil, data: .pauseEnded)
  }

  @Test func withNoPauseObservationNothingIsPaused() {
    let other = Observation(id: "a", source: .presence, at: 5, sessionID: nil, data: .screenLocked)
    let history = PauseHistory(observations: [other])
    #expect(!history.isPaused(at: 100))
    #expect(history.ranges(in: TimeRange(start: 0, end: 100)).isEmpty)
    #expect(!PauseHistory(observations: []).isPaused(at: 0))
  }

  @Test func afterAStartEverythingFromItsTimeOnIsPaused() {
    let history = PauseHistory(observations: [start("a", 10)])
    #expect(!history.isPaused(at: 9))
    #expect(history.isPaused(at: 10))
    #expect(history.isPaused(at: 1_000_000))
  }

  @Test func theStartMomentIsPausedAndTheEndMomentIsNot() {
    let history = PauseHistory(observations: [start("a", 10), end("b", 20)])
    #expect(history.isPaused(at: 10))
    #expect(history.isPaused(at: 19))
    #expect(!history.isPaused(at: 20))
    #expect(!history.isPaused(at: 25))
  }

  @Test func aSecondStartDuringAPauseChangesNothing() {
    let history = PauseHistory(observations: [start("a", 10), start("b", 15), end("c", 20)])
    #expect(history.ranges(in: TimeRange(start: 0, end: 100)) == [TimeRange(start: 10, end: 20)])
  }

  @Test func anEndOutsideAPauseChangesNothing() {
    let history = PauseHistory(observations: [end("a", 5), start("b", 10), end("c", 20), end("d", 30)])
    #expect(history.ranges(in: TimeRange(start: 0, end: 100)) == [TimeRange(start: 10, end: 20)])
    #expect(!history.isPaused(at: 5))
  }

  @Test func observationsAtOneTimeComeInTheOrderOfTheirIdentifiers() {
    let startFirst = PauseHistory(observations: [end("b", 10), start("a", 10)])
    #expect(!startFirst.isPaused(at: 10))
    #expect(startFirst.ranges(in: TimeRange(start: 0, end: 100)).isEmpty)
    let endFirst = PauseHistory(observations: [start("b", 10), end("a", 10)])
    #expect(endFirst.isPaused(at: 10))
    #expect(endFirst.ranges(in: TimeRange(start: 0, end: 100)) == [TimeRange(start: 10, end: 100)])
  }

  @Test func theOrderOfTheInputDoesNotMatter() {
    let history = PauseHistory(observations: [end("c", 20), start("a", 10)])
    #expect(history.ranges(in: TimeRange(start: 0, end: 100)) == [TimeRange(start: 10, end: 20)])
  }

  @Test func everyOtherKindIsIgnored() {
    let others = [
      Observation(id: "a", source: .manual, at: 10, sessionID: nil, data: .pinEnded),
      Observation(id: "b", source: .presence, at: 12, sessionID: nil, data: .systemSlept),
    ]
    let history = PauseHistory(observations: others + [start("c", 11), end("d", 20)])
    #expect(history.ranges(in: TimeRange(start: 0, end: 100)) == [TimeRange(start: 11, end: 20)])
  }

  @Test func rangesCutAPauseAtTheEndsOfTheRange() {
    let history = PauseHistory(observations: [start("a", 10), end("b", 20), start("c", 40)])
    #expect(
      history.ranges(in: TimeRange(start: 15, end: 50)) == [
        TimeRange(start: 15, end: 20), TimeRange(start: 40, end: 50),
      ])
    #expect(history.ranges(in: TimeRange(start: 20, end: 40)).isEmpty)
    #expect(history.ranges(in: TimeRange(start: 12, end: 18)) == [TimeRange(start: 12, end: 18)])
  }

  @Test func anOpenPauseRunsUpToTheEndOfTheRange() {
    let history = PauseHistory(observations: [start("a", 10)])
    #expect(history.ranges(in: TimeRange(start: 0, end: 30)) == [TimeRange(start: 10, end: 30)])
    #expect(history.ranges(in: TimeRange(start: 40, end: 60)) == [TimeRange(start: 40, end: 60)])
  }

  @Test func anEmptyRangeAndAPauseAtTheRangeEndGiveNothing() {
    let history = PauseHistory(observations: [start("a", 10), end("b", 30)])
    #expect(history.ranges(in: TimeRange(start: 20, end: 20)).isEmpty)
    #expect(history.ranges(in: TimeRange(start: 0, end: 10)).isEmpty)
    let open = PauseHistory(observations: [start("a", 10)])
    #expect(open.ranges(in: TimeRange(start: 20, end: 20)).isEmpty)
    #expect(open.ranges(in: TimeRange(start: 0, end: 10)).isEmpty)
  }

  /// The latest pause observation at or before `moment`, by time and then identifier, is a start.
  private func pausedByDefinition(_ observations: [Observation], at moment: Int64) -> Bool {
    let latest =
      observations
      .filter { $0.at <= moment }
      .max { ($0.at, $0.id) < ($1.at, $1.id) }
    return latest?.data.kind == .pauseStarted
  }

  private func joined(_ ranges: [TimeRange]) -> [TimeRange] {
    ranges.reduce(into: []) { result, range in
      if let last = result.last, last.end == range.start {
        result[result.count - 1] = TimeRange(start: last.start, end: range.end)
      } else {
        result.append(range)
      }
    }
  }

  @Test func theAnswersFollowTheLatestPauseObservationAtOrBeforeTheMoment() {
    var generator = SeededGenerator(seed: 29)
    let range = TimeRange(start: 0, end: 50)
    for _ in 0..<300 {
      let count = Int.random(in: 0...14, using: &generator)
      let observations = (0..<count).map { index -> Observation in
        let at = Int64.random(in: 0..<40, using: &generator)
        let id = "id-\(Int.random(in: 0..<4, using: &generator))-\(index)"
        return Bool.random(using: &generator) ? start(id, at) : end(id, at)
      }
      let history = PauseHistory(observations: observations)
      var expected: [TimeRange] = []
      for moment in range.start..<range.end {
        let paused = pausedByDefinition(observations, at: moment)
        #expect(history.isPaused(at: moment) == paused)
        if paused {
          expected.append(TimeRange(start: moment, end: moment + 1))
        }
      }
      #expect(joined(history.ranges(in: range)) == joined(expected))
    }
  }
}
