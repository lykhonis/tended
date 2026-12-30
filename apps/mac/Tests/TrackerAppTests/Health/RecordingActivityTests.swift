import Foundation
import Testing
import TrackerCollect
import TrackerConfig
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct RecordingActivityTests {
  private let activity = RecordingActivity()

  @Test func aFailureThatRepeatsIsShownOnce() {
    for _ in 1...3 { activity.failed(SampleError("database is locked"), .spool(.reading("one.jsonl"))) }
    activity.failed(SampleError("database is locked"), .spool(.reading("two.jsonl")))
    #expect(activity.failures.count == 1)
    #expect(activity.failures.first?.technical == "database is locked")
  }

  @Test func eachSpoolFailureGoesOnlyWithItsOwnSuccess() {
    let works: [SpoolWork] = [
      .listing, .listingAside, .positions, .reading("one"), .reading("two"), .cleaning("one"), .cleaning("two"),
      .status,
    ]
    for work in works { activity.report(work, .failure(SampleError("\(work)"))) }
    for (index, work) in works.enumerated() {
      #expect(activity.failures.count == works.count - index)
      activity.report(work, .success(()))
      #expect(!activity.failures.contains { $0.technical == "\(work)" })
    }
    #expect(activity.failures.isEmpty)
  }

  @Test func eachPresenceFailureGoesOnlyWithItsOwnSuccess() {
    for work in PresenceWork.allCases { activity.report(work, .failure(SampleError("\(work)"))) }
    for (index, work) in PresenceWork.allCases.enumerated() {
      #expect(activity.failures.count == PresenceWork.allCases.count - index)
      activity.report(work, .success(()))
      #expect(!activity.failures.contains { $0.technical == "\(work)" })
    }
    #expect(activity.failures.isEmpty)
  }

  @Test func runningTimeThatIsNeverStoredStaysAFailureWhileInputIsStored() async throws {
    let monitor = PresenceMonitor(
      system: ThreeMinutes(), store: FakeStore(), runs: DyingRuns(), now: { 0 }, report: activity.report)
    try await monitor.run()
    #expect(activity.failures.map(\.technical) == ["no sign of life"])
  }

  @Test func aPartThatNoLongerRunsAsksForANewStartOfTheApp() {
    for source in [RecordingActivity.Source.reader, .monitor] {
      let activity = RecordingActivity()
      activity.failed(SampleError("cannot watch"), source)
      #expect(activity.failures.map(\.technical) == ["cannot watch"])
      #expect(activity.failures.allSatisfy { $0.text.hasSuffix("Quit and open the app again.") })
      activity.ended(source)
      #expect(activity.failures.map(\.technical) == [nil])
      #expect(activity.failures.allSatisfy { $0.text.hasSuffix("Quit and open the app again.") })
      #expect(!activity.isStoring)
    }
    activity.failed(SampleError("database is locked"), .spool(.reading("one")))
    #expect(activity.failures.allSatisfy { !$0.text.contains("Quit") })
  }

  @Test func aFailureShowsInABannerAndGoesAgain() async {
    let bench = HealthBench()
    await bench.model.check()
    let following = Task { await bench.model.follow() }
    bench.activity.failed(SampleError("database is locked"), .presence(.storage))
    await until { !bench.model.banners.isEmpty }
    #expect(bench.model.banners.map(\.explanation) == bench.activity.failures)
    #expect(bench.model.status == .known(.recording))
    bench.activity.report(.storage, .success(()))
    await until { bench.model.banners.isEmpty }
    #expect(bench.model.banners.isEmpty)
    following.cancel()
  }

  @Test(arguments: [
    (RecordingActivity.Source.presence(.storage), RecordingIndicator.notRecording),
    (.presence(.runningTime), .notRecording), (.presence(.wakeTime), .notRecording),
    (.spool(.listing), .notRecording), (.spool(.reading("one.jsonl")), .notRecording),
    (.spool(.positions), .recording), (.spool(.listingAside), .recording), (.spool(.cleaning("one.jsonl")), .recording),
    (.spool(.status), .recording),
    (.reader, .notRecording), (.monitor, .notRecording),
  ])
  func whatIsNotStoredShowsInTheMenuBar(source: RecordingActivity.Source, indicator: RecordingIndicator) async {
    let bench = HealthBench()
    await bench.model.check()
    #expect(bench.model.menuBarIndicator == .recording)
    bench.activity.failed(SampleError("database is locked"), source)
    await bench.model.refresh()
    #expect(bench.model.menuBarIndicator == indicator)
    #expect(bench.model.status == .known(.recording))
    bench.activity.works(source)
    await bench.model.refresh()
    #expect(bench.model.menuBarIndicator == .recording)
  }

  @Test(arguments: [
    (ConfigSideWork.status, "The status file of the configuration could not be written."),
    (.schema, "A file beside the configuration file could not be written."),
    (.guide, "A file beside the configuration file could not be written."),
    (.keptHash, "The state of the configuration file could not be stored."),
  ])
  func aFailedSideWorkOfTheConfigurationShowsWithItsWordsAndLosesNothing(work: ConfigSideWork, text: String) {
    activity.report(work, .failure(SampleError("no space")))
    #expect(activity.failures == [Explanation(text: text, technical: "no space")])
    #expect(activity.isStoring)
  }

  @Test(arguments: ConfigSideWork.allCases)
  func aSideWorkThatSucceedsAgainIsTakenAwayAndTheChangeIsGiven(work: ConfigSideWork) async {
    activity.report(work, .failure(SampleError("no space")))
    var changes = activity.changes.makeAsyncIterator()
    await changes.next()
    activity.report(work, .success(()))
    #expect(activity.failures.isEmpty)
    await changes.next()
  }

  @Test func aFailureOfTheSchemaAndOneOfTheGuideShowAsOneBanner() {
    activity.report(ConfigSideWork.schema, .failure(SampleError("no space")))
    activity.report(ConfigSideWork.guide, .failure(SampleError("no space")))
    #expect(activity.failures.count == 1)
    activity.report(ConfigSideWork.schema, .success(()))
    #expect(activity.failures.count == 1)
    activity.report(ConfigSideWork.guide, .success(()))
    #expect(activity.failures.isEmpty)
  }
}

/// Input in each of three minutes.
private struct ThreeMinutes: PresenceSystem {
  func timeZone() -> String { "Europe/Madrid" }
  func events() -> AsyncStream<PresenceEvent> {
    AsyncStream { events in
      for minute in 1...3 {
        let signal = PresenceSignal.minuteEnded(secondsSinceInput: 10, secondsSinceWake: .success(5000))
        events.yield(PresenceEvent(signal: signal, at: Int64(minute) * 60_000))
      }
      events.finish()
    }
  }
}

private struct DyingRuns: RunRecording {
  func startRun(at: Int64) throws -> String { "run" }
  func runAlive(id: String, at: Int64) throws { throw SampleError("no sign of life") }
  func stopRun(id: String, at: Int64) throws { throw SampleError("no sign of life") }
}
