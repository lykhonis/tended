import Dispatch
import Testing
import TrackerCore

@testable import TrackerApp

/// The line of the popover for activity that was not recorded.
@MainActor @Suite struct ReviewedLossesTests {
  private static let line = Overview.Problem(text: "Some activity was not recorded", action: .review)

  private func lose(_ dropped: Int, _ bench: HealthBench) async {
    bench.store.health.withLock { $0 = .success(.sample(issues: [.damaged: 1], dropped: [.writeFailed: dropped])) }
    await bench.model.refresh()
  }

  @Test func itAppearsGoesAndReturnsWhenTheCountGrows() async {
    let bench = HealthBench()
    await bench.model.check()
    #expect(bench.model.overview.problem == nil)
    await lose(3, bench)
    #expect(bench.model.overview.problem == Self.line)
    #expect(bench.model.overview.title == "Recording")

    await bench.model.review()
    #expect(bench.model.overview.problem == nil)
    #expect(bench.model.missingEvents != nil)
    await lose(3, bench)
    #expect(bench.model.overview.problem == nil)
    await lose(4, bench)
    #expect(bench.model.overview.problem == Self.line)
  }

  @Test func aRestartKeepsWhatWasReviewed() async {
    let preferences = MemoryPreferences()
    let bench = HealthBench(preferences: preferences)
    await bench.model.check()
    await lose(3, bench)
    await bench.model.review()

    let restarted = HealthBench(preferences: preferences)
    restarted.store.health.withLock { $0 = .success(.sample(issues: [.damaged: 1], dropped: [.writeFailed: 3])) }
    await restarted.model.check()
    #expect(restarted.model.overview.problem == nil)
    await lose(4, restarted)
    #expect(restarted.model.overview.problem == Self.line)
  }

  @Test func whatANewDatabaseAlreadyMissesIsTold() async {
    let preferences = MemoryPreferences()
    preferences.store("100", for: .reviewedLosses)
    let bench = HealthBench(preferences: preferences)
    bench.store.health.withLock { $0 = .success(.sample(dropped: [.writeFailed: 3])) }
    await bench.model.check()
    #expect(bench.model.overview.problem == Self.line)
  }

  @Test func aSlowReadDoesNotBringBackWhatWasReviewed() async {
    let bench = HealthBench()
    await bench.model.check()
    await lose(1, bench)
    let isReading = SharedValue(false)
    let isHeld = SharedValue(true)
    bench.store.slowRead.withLock {
      $0 = {
        isReading.value = true
        hold { isHeld.value }
      }
    }
    let slow = Task { await bench.model.refresh() }
    await until { isReading.value }
    bench.store.health.withLock { $0 = .success(.sample(issues: [.damaged: 1], dropped: [.writeFailed: 3])) }
    let review = Task { await bench.model.review() }
    try? await Task.sleep(for: .milliseconds(200))
    isHeld.value = false
    _ = await (slow.value, review.value)
    #expect(bench.model.missingEvents?.total == 4)
    #expect(bench.model.overview.problem == nil)
  }

  @Test func withANewDatabaseTheCountStartsAgain() async {
    let preferences = MemoryPreferences()
    preferences.store("100", for: .reviewedLosses)
    let bench = HealthBench(preferences: preferences)
    await bench.model.check()
    #expect(bench.model.overview.problem == nil)
    await lose(1, bench)
    #expect(bench.model.overview.problem == Self.line)
  }

  @Test func aStateOtherThanRecordingAndAFailureComeFirst() async {
    let notInstalled = HealthBench(state: .notInstalled)
    await notInstalled.model.check()
    await lose(3, notInstalled)
    #expect(notInstalled.model.overview.problem?.action == .change(.install))

    let failing = HealthBench()
    failing.activity.failed(SampleError("locked"), .presence(.storage))
    await failing.model.check()
    await lose(3, failing)
    #expect(failing.model.overview.problem?.action == .details)
  }
}
