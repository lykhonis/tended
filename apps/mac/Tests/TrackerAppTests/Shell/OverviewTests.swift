import Foundation
import Testing
import TrackerCore
import TrackerSetup

@testable import TrackerApp

/// What the popover shows.
@MainActor @Suite struct OverviewTests {
  @Test func recordingShowsTheLastTimeAndNoProblem() async {
    let bench = HealthBench()
    bench.store.health.withLock { $0 = .success(.sample(lastActivityAt: 1_768_471_200_000)) }
    await bench.model.check()
    #expect(bench.model.overview.title == "Recording")
    #expect(bench.model.overview.detail == bench.model.lastActivity)
    #expect(bench.model.overview.problem == nil)
  }

  @Test(
    arguments: [
      (PluginHealth.notInstalled, "Plugin not installed", PluginAction.install),
      (.damaged, "Plugin damaged", .repair),
      (.outdated, "Plugin outdated", .update),
      (.foreignFolder, "Folder name taken", nil),
      (.notLoaded, "Plugin not loaded", nil),
      (.loadFailed(message: "no such export"), "Plugin failed to load", nil),
    ] as [(PluginHealth, String, PluginAction?)])
  func aProblemIsOneLineWithOneAction(plugin: PluginHealth, text: String, change: PluginAction?) async {
    let bench = HealthBench(state: plugin)
    await bench.model.check()
    #expect(bench.model.overview.title == "Not recording")
    #expect(bench.model.overview.problem?.text == text)
    #expect(bench.model.overview.problem?.action == change.map { .change($0) } ?? .details)
  }

  @Test(arguments: [PluginHealth.notAsked, .loading])
  func aPluginInPlaceWithNothingToRecordIsCalm(health: PluginHealth) async {
    let bench = HealthBench(state: health, spool: SpoolStatus(folder: .ok, liveServerWriters: 0))
    await bench.model.check()
    #expect(bench.model.overview.title == "Ready")
    #expect(bench.model.overview.detail == "Recording starts with the next opencode session.")
    #expect(bench.model.overview.problem == nil)
    #expect(bench.model.menuBarIndicator == .ready)
    #expect(bench.model.summary?.title == "Ready")
    #expect(bench.model.canRemovePlugin && bench.model.pluginAction == nil)

    bench.activity.failed(SampleError("database is locked"), .presence(.storage))
    await bench.model.refresh()
    #expect(bench.model.overview.problem?.text == bench.activity.failures.first?.text)
    #expect(bench.model.menuBarIndicator == .notRecording)
  }

  @Test func aFailureShowsAlsoWhileRecording() async {
    let bench = HealthBench()
    bench.activity.failed(SampleError("database is locked"), .presence(.storage))
    await bench.model.check()
    #expect(bench.model.overview.title == "Recording")
    #expect(bench.model.overview.problem?.text == bench.activity.failures.first?.text)
  }

  @Test func whyThePluginCannotBeChangedIsToldWhereAChangeIsOffered() async {
    let reason = Explanation.of(InstallError.outsideSandbox).text
    let bench = HealthBench(canChangePlugin: false)
    for state in [PluginHealth.notInstalled, .damaged, .outdated] {
      bench.installer.set { $0.check = .success(state) }
      await bench.model.check()
      #expect(bench.model.pluginChangeRefusal == reason)
      #expect(bench.model.overview.problem?.refusal == reason)
    }
    // The settings offer to remove the plugin, and the popover only leads there.
    bench.installer.set { $0.check = .success(.notLoaded) }
    await bench.model.check()
    #expect(bench.model.pluginChangeRefusal == reason)
    #expect(bench.model.overview.problem != nil && bench.model.overview.problem?.refusal == nil)

    bench.installer.set { $0.check = .success(.foreignFolder) }
    await bench.model.check()
    #expect(bench.model.pluginChangeRefusal == nil)
  }

  @Test(arguments: [PluginHealth.notInstalled, .outdated, .installed])
  func nothingIsRefusedWhereTheBuildMayChangeThePlugin(state: PluginHealth) async {
    let bench = HealthBench(state: state)
    await bench.model.check()
    #expect(bench.model.pluginChangeRefusal == nil && bench.model.overview.problem?.refusal == nil)
  }

  @Test func aCheckThatThrowsShowsItsError() async {
    let bench = HealthBench()
    bench.installer.set { $0.check = .failure(OpencodeError.notFound) }
    await bench.model.check()
    #expect(bench.model.overview.title == "Not checked")
    #expect(bench.model.overview.problem?.text == Explanation.of(OpencodeError.notFound).text)
  }

  @Test func beforeTheFirstCheckNothingIsClaimed() {
    let overview = HealthBench().model.overview
    #expect(overview.title == "Checking" && overview.detail == "Asking opencode")
    #expect(overview.problem == nil && overview.ribbon == .resting())
  }

  @Test func everyActionHasItsOwnTitle() {
    let actions: [Overview.Action] = [.change(.install), .change(.repair), .change(.update), .details, .review]
    #expect(Set(actions.map(\.title)).count == actions.count)
  }

  @Test func theRibbonShowsOnlyTheInputMinutesOfTodayAndFollowsTheClock() async throws {
    let bench = HealthBench()
    // 15 January 2026, 10:00 UTC.
    bench.now.value = 1_768_471_200_000
    bench.store.inputMinutes.withLock { $0 = [1_768_471_200_000] }
    await bench.model.check()
    let query = try #require(bench.store.queries.withLock { $0.last })
    #expect(query.kinds == ["input.minute"])
    #expect(query.range == TimeRange(start: 1_768_435_200_000, end: 1_768_521_600_000))
    #expect(bench.model.overview.ribbon.bars[20] > 0)
    #expect(bench.model.overview.ribbon.current == 20)

    bench.now.value += 86_400_000 + 1_800_000
    bench.store.inputMinutes.withLock { $0 = [] }
    await bench.model.refresh()
    #expect(bench.model.overview.ribbon.current == 21)
    #expect(bench.model.overview.ribbon.bars.allSatisfy { $0 == 0 })
  }
}
