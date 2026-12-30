import Testing
import TrackerCollect
import TrackerCore

@Suite struct InputMinuteTests {
  private let bench: PresenceBench

  init() throws {
    bench = try PresenceBench()
  }

  @Test func inputIsWrittenWhenItsMinuteEnds() async throws {
    try await bench.run(.sample(at: time("10:01:00"), lastInput: time("10:00:45")))
    #expect(try minutes() == [minute("10:00:00", lastInputAt: time("10:00:45"))])
  }

  @Test func inputAfterTheSampleBelongsToTheNextMinute() async throws {
    try await bench.run(
      .sample(at: time("10:01:00"), lastInput: time("09:59:59")),
      .check { [bench] () throws in #expect(try bench.observations(.inputMinute).isEmpty) },
      .sample(at: time("10:02:00"), lastInput: time("10:01:10")))
    #expect(try minutes() == [minute("10:01:00", lastInputAt: time("10:01:10"))])
  }

  @Test func inputBetweenTheBoundaryAndTheSampleCountsForBothMinutes() async throws {
    try await bench.run(
      .sample(at: time("10:01:03"), lastInput: time("10:01:02")),
      .sample(at: time("10:02:00"), lastInput: time("10:01:02")))
    #expect(
      try minutes() == [
        minute("10:00:00", lastInputAt: time("10:00:59", milliseconds: 999)),
        minute("10:01:00", lastInputAt: time("10:01:02")),
      ])
  }

  @Test func inputBeforeTheMinuteIsNotWritten() async throws {
    try await bench.run(.sample(at: time("10:01:00"), lastInput: time("09:58:30")))
    #expect(try minutes().isEmpty)
  }

  @Test func aLateSampleIsNotWritten() async throws {
    try await bench.run(.sample(at: time("10:01:06"), lastInput: time("10:00:45")))
    #expect(try minutes().isEmpty)
  }

  @Test func aSampleThatIsHandledLateKeepsItsOwnTime() async throws {
    let system = FakePresence(
      startingAt: time("10:00:30"), [.sample(at: time("10:01:00"), lastInput: time("10:00:45"))])
    try await PresenceMonitor(
      system: system, store: bench.store, runs: bench.runs, now: { system.now + 20_000 },
      report: { if case .failure(let error) = $1 { Issue.record(error) } }
    ).run()
    #expect(try minutes() == [minute("10:00:00", lastInputAt: time("10:00:45"))])
  }

  @Test func aRestartInsideAMinuteStoresItOnce() async throws {
    try await bench.run(.sample(at: time("10:01:00"), lastInput: time("10:00:45")))
    try await bench.run(
      from: time("10:01:01"), .sample(at: time("10:01:03"), lastInput: time("10:01:02")))
    #expect(try minutes() == [minute("10:00:00", lastInputAt: time("10:00:45"))])
    #expect(bench.failures.isEmpty)
  }

  @Test func inputBeforeASleepIsNotInputAfterIt() async throws {
    try await bench.run(
      .asleep(from: time("10:00:40"), until: time("13:00:40")),
      .sample(at: time("13:01:00"), lastInput: time("10:00:30")))
    #expect(try minutes().isEmpty)
  }

  @Test func inputBeforeSeveralSleepsIsNotInputAfterThem() async throws {
    try await bench.run(
      .asleep(from: time("10:00:40"), until: time("11:00:50")),
      .sample(at: time("11:01:00"), lastInput: time("10:00:30")),
      .asleep(from: time("11:01:05"), until: time("12:00:50")),
      .sample(at: time("12:01:00"), lastInput: time("10:00:30")),
      .asleep(from: time("12:01:02"), until: time("13:00:58")),
      .sample(at: time("13:01:00"), lastInput: time("10:00:30")))
    #expect(try minutes().isEmpty)
  }

  @Test func aSampleAtTheWakeDoesNotHideTheSleepFromTheNext() async throws {
    try await bench.run(
      .asleep(from: time("10:00:40"), until: time("13:00:02")),
      .sample(at: time("13:00:02"), lastInput: time("10:00:30")),
      .sample(at: time("13:01:00"), lastInput: time("10:00:30")))
    #expect(try minutes().isEmpty)
  }

  @Test func inputAfterAWakeIsWritten() async throws {
    try await bench.run(
      .asleep(from: time("10:00:40"), until: time("13:00:40")),
      .sample(at: time("13:01:00"), lastInput: time("13:00:45")))
    #expect(try minutes() == [minute("13:00:00", lastInputAt: time("13:00:45"))])
  }

  @Test func anAppStartedAfterAWakeFollowsTheSameRule() async throws {
    try await bench.run(
      from: time("13:00:50"),
      .asleep(from: time("10:00:40"), until: time("13:00:40")),
      .sample(at: time("13:01:00"), lastInput: time("10:00:30")),
      .sample(at: time("13:02:00"), lastInput: time("13:01:20")))
    #expect(try minutes() == [minute("13:01:00", lastInputAt: time("13:01:20"))])
  }

  @Test func anUnknownTimeOfTheLastWakeIsReportedAndWritesNoMinute() async throws {
    try await bench.run(.sampleWithoutWakeTime(at: time("10:01:00"), lastInput: time("10:00:45")))
    #expect(try minutes().isEmpty)
    #expect(bench.failures.count == 1)
    #expect(try bench.runRows() == ["\(time("10:00:30"))|\(time("10:01:00"))|\(time("10:01:00"))"])
  }

  @Test func theLimitsOfTheMinuteAndOfTheToleranceAreIncluded() {
    let boundary = time("10:01:00")
    #expect(sample(at: boundary, 60) == input(time("10:00:00")))
    #expect(sample(at: boundary, 60.001) == nil)
    #expect(sample(at: boundary, 0) == input(boundary - 1))
    #expect(sample(at: boundary + 5000, 10) == input(boundary - 5000))
    #expect(sample(at: boundary + 5001, 10) == nil)
    #expect(sample(at: boundary - 1, 0) == nil)
  }

  @Test func onlyInputLaterThanTheWakeCounts() {
    let boundary = time("10:01:00")
    #expect(sample(at: boundary, 20, sinceWake: 20.001) == input(boundary - 20_000))
    #expect(sample(at: boundary, 20, sinceWake: 20) == nil)
    #expect(sample(at: boundary, 20, sinceWake: 19.999) == nil)
    #expect(sample(at: boundary, 20, sinceWake: .nan) == nil)
  }

  @Test(arguments: [Double.infinity, -.infinity, .nan, .greatestFiniteMagnitude])
  func aTimeThatIsNoTimeIsNotWritten(seconds: Double) {
    #expect(sample(at: time("10:01:00"), seconds) == nil)
  }

  private func sample(at now: Int64, _ sinceInput: Double, sinceWake: Double = 3600) -> ObservationData? {
    PresenceSampling.inputMinute(at: now, secondsSinceInput: sinceInput, secondsSinceWake: sinceWake)?.data
  }

  private func minutes() throws -> [Observation] { try bench.observations(.inputMinute) }

  private func input(_ at: Int64) -> ObservationData { .inputMinute(lastInputAt: at) }

  private func minute(_ start: String, lastInputAt: Int64) -> Observation {
    Observation(
      id: "input-\(time(start) / 60_000)", source: .presence, at: time(start), sessionID: nil,
      data: input(lastInputAt))
  }
}
