import Foundation
import Testing
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct HealthStateTests {
  nonisolated private static let plugins: [PluginHealth] = [
    .notInstalled, .foreignFolder, .damaged, .outdated, .installed, .notAsked, .loading, .notLoaded,
    .loadFailed(message: "no such export"),
  ]
  nonisolated private static let spools = [
    SpoolStatus(folder: .ok, liveServerWriters: 1), SpoolStatus(folder: .ok, liveServerWriters: 0),
    SpoolStatus(folder: .missing, liveServerWriters: 0), SpoolStatus(folder: .notWritable, liveServerWriters: 1),
  ]

  @Test(arguments: plugins, spools)
  func theStateIsTheOneOfRecordingHealth(plugin: PluginHealth, spool: SpoolStatus) async {
    let bench = HealthBench(state: plugin, spool: spool)
    await bench.model.check()
    #expect(
      bench.model.status
        == .known(
          RecordingHealth.state(plugin: plugin, spool: spool, wroteSinceAsked: spool.liveServerWriters > 0)))
  }

  @Test(
    arguments: [
      (PluginHealth.installed, "Recording", nil, true),
      (.notInstalled, "Plugin not installed", .install, false),
      (.damaged, "Plugin damaged", .repair, true),
      (.outdated, "Plugin outdated", .update, true),
      (.foreignFolder, "Folder name taken", nil, false),
      (.notLoaded, "Plugin not loaded", nil, true),
      (.loadFailed(message: "no such export"), "Plugin failed to load", nil, true),
    ] as [(PluginHealth, String, PluginAction?, Bool)])
  func eachPluginStateHasItsTitleAndActions(
    plugin: PluginHealth, title: String, action: PluginAction?, canRemove: Bool
  ) async {
    let bench = HealthBench(state: plugin)
    await bench.model.check()
    #expect(bench.model.summary?.title == title)
    #expect(bench.model.pluginAction == action)
    #expect(bench.model.canRemovePlugin == canRemove)
  }

  @Test(
    arguments: [
      (RecordingState.recording, false),
      (.ready, false),
      (.plugin(.notInstalled), false),
      (.plugin(.foreignFolder), false),
      (.plugin(.damaged), false),
      (.plugin(.outdated), false),
      (.plugin(.installed), true),
      (.plugin(.notAsked), true),
      (.plugin(.loading), true),
      (.plugin(.notLoaded), true),
      (.plugin(.loadFailed(message: "no such export")), true),
      (.spoolFolder(.missing), false),
      (.spoolFolder(.notWritable), false),
      (.notWriting, true),
    ] as [(RecordingState, Bool)])
  func onlyAStateTheOwnerMayHaveSolvedInOpencodeIsCheckedAgain(state: RecordingState, canCheckAgain: Bool) {
    let paths = AppPaths(bundleName: "Tended Dev", homeDirectory: "/Users/sample")
    let summary = RecordingSummary.of(state, paths: paths, foreignFolder: nil)
    #expect(summary.canCheckAgain == canCheckAgain)
  }

  @Test(arguments: [
    (SpoolStatus(folder: .missing, liveServerWriters: 0), "Storage folder missing"),
    (SpoolStatus(folder: .notWritable, liveServerWriters: 1), "Storage folder not writable"),
    (SpoolStatus(folder: .ok, liveServerWriters: 0), "Plugin not writing"),
  ])
  func eachSpoolStateHasItsTitle(spool: SpoolStatus, title: String) async {
    let bench = HealthBench(state: .installed, spool: spool)
    await bench.model.check()
    #expect(bench.model.summary?.title == title)
    #expect(bench.model.canRemovePlugin)
  }

  @Test func whatOpencodeSaidIsApartFromThePlainWords() async {
    let bench = HealthBench(state: .loadFailed(message: "no such export: tui"))
    await bench.model.check()
    #expect(bench.model.summary?.detail?.technical == "no such export: tui")
    #expect(bench.model.summary?.detail?.text.contains("no such export") == false)
    #expect(
      bench.model.summary?.detail?.text
        == "opencode could not start the plugin. Type /reload in opencode, then check again.")
  }

  @Test func aFolderIsOnlyNamedWhereTheOwnerHasToGoThere() async {
    let foreign = HealthBench(state: .foreignFolder)
    await foreign.model.check()
    #expect(foreign.model.summary?.detail?.folder == FakeInstaller.samplePlan.pluginFolder)

    let locked = HealthBench(state: .installed, spool: SpoolStatus(folder: .notWritable, liveServerWriters: 0))
    await locked.model.check()
    #expect(locked.model.summary?.detail?.folder == "/Users/sample/Library/Application Support/Tended Dev/spool")

    for state in [PluginHealth.notInstalled, .damaged, .outdated, .notLoaded, .loadFailed(message: "x"), .installed] {
      let bench = HealthBench(state: state)
      await bench.model.check()
      #expect(bench.model.summary?.detail?.folder == nil)
      #expect(!bench.installer.calls.contains(.folder))
    }
  }

  @Test func whileRecordingThereIsNothingToExplain() async {
    let bench = HealthBench()
    await bench.model.check()
    #expect(bench.model.summary?.detail == nil)
  }

  @Test func beforeTheFirstCheckThereIsNothingToShow() {
    let bench = HealthBench()
    #expect(bench.model.status == .checking)
    #expect(bench.model.summary == nil)
    #expect(bench.model.lastActivity == nil)
    #expect(bench.model.missingEvents == nil)
    #expect(bench.model.pluginAction == nil)
    #expect(!bench.model.canRemovePlugin)
  }

  @Test func aCheckThatThrowsShowsItsErrorAndClaimsNoState() async {
    let bench = HealthBench()
    await bench.model.check()
    bench.installer.set { $0.check = .failure(OpencodeError.notFound) }
    await bench.model.check()
    #expect(bench.model.status == .unknown)
    #expect(bench.model.summary?.title == "Not checked")
    #expect(bench.model.summary?.detail == Explanation.of(OpencodeError.notFound))

    bench.installer.set { $0.check = .success(.installed) }
    await bench.model.check()
    #expect(bench.model.status == .known(.recording))
  }

  @Test func aCheckThatFailedIsRepeatedWhenSomethingIsRecorded() async {
    let bench = HealthBench()
    bench.installer.set { $0.check = .failure(OpencodeError.timedOut) }
    await bench.model.check()
    #expect(bench.model.menuBarIndicator == .notRecording)
    let following = Task { await bench.model.follow() }
    bench.installer.set { $0.check = .success(.installed) }
    bench.activity.stored()
    await until { bench.model.menuBarIndicator == .recording }
    #expect(bench.model.status == .known(.recording))
    #expect(bench.installer.calls == [.check, .check])
    following.cancel()
  }

  @Test func automaticChecksKeepAMinuteApart() async {
    let bench = HealthBench()
    bench.installer.set { $0.check = .failure(OpencodeError.timedOut) }
    await bench.model.check()
    let following = Task { await bench.model.follow() }
    for _ in 1...50 { await look(bench) }
    #expect(bench.installer.calls.count == 2)

    bench.now.value += 59_999
    await look(bench)
    #expect(bench.installer.calls.count == 2)
    await bench.model.check()
    #expect(bench.installer.calls.count == 3)

    bench.now.value += 1
    await look(bench)
    #expect(bench.installer.calls.count == 4)
    following.cancel()
    await following.value
  }

  @Test func aSlowAutomaticCheckHoldsUpNothingAndIsAwaitedAtTheStop() async {
    let bench = HealthBench()
    bench.installer.set { $0.check = .failure(OpencodeError.timedOut) }
    await bench.model.check()
    let hasStopped = SharedValue(false)
    let following = Task {
      await bench.model.follow()
      hasStopped.value = true
    }
    bench.installer.set { $0.checkIsHeld = true }
    bench.activity.stored()
    await until { bench.installer.calls.count == 2 }

    bench.now.value += 120_000
    bench.activity.report(.storage, .failure(SampleError("database is locked")))
    await until { !bench.model.banners.isEmpty }
    #expect(bench.model.banners.map(\.explanation.technical) == ["database is locked"])
    await bench.looks.again()
    #expect(bench.installer.calls.count == 2)

    following.cancel()
    try? await Task.sleep(for: .milliseconds(50))
    #expect(!hasStopped.value)
    bench.installer.set { $0.checkIsHeld = false }
    await following.value
    #expect(!bench.model.isChecking)
    #expect(bench.installer.calls.count == 2)
  }

  @Test(arguments: [PluginHealth.notLoaded, .loading])
  func aPluginThatIsNotLoadedYetIsCheckedAgain(health: PluginHealth) async {
    let bench = HealthBench(state: health, spool: SpoolStatus(folder: .ok, liveServerWriters: 0))
    await bench.model.check()
    let following = Task { await bench.model.follow() }
    bench.installer.set { $0.check = .success(.installed) }
    bench.spool.value = SpoolStatus(folder: .ok, liveServerWriters: 1)
    bench.activity.stored()
    await until { bench.installer.calls.count == 2 && bench.model.status == .known(.recording) }
    #expect(bench.model.status == .known(.recording))
    #expect(bench.installer.calls == [.check, .check])
    following.cancel()
  }

  @Test func automaticChecksThatDoNotHelpBecomeRarer() async {
    let bench = HealthBench(state: .notLoaded)
    await bench.model.check()
    let following = Task { await bench.model.follow() }
    var checks: [Int] = []
    for minute in 0...40 {
      let before = bench.installer.calls.count
      await look(bench)
      if bench.installer.calls.count > before { checks.append(minute) }
      bench.now.value += 60_000
    }
    #expect(checks == [0, 1, 3, 7, 15, 31])
    following.cancel()
    await following.value
  }

  @Test func whatTheOwnerCanDoAboutAPluginThatIsNotLoadedIsSaid() async {
    let bench = HealthBench(state: .notLoaded)
    await bench.model.check()
    #expect(bench.model.summary?.detail?.text == "Type /reload in opencode, then check again.")
    #expect(bench.model.canCheckAgain)
    bench.installer.set { $0.check = .failure(OpencodeError.timedOut) }
    await bench.model.check()
    #expect(bench.model.canCheckAgain)
    bench.installer.set { $0.check = .success(.installed) }
    await bench.model.check()
    #expect(!bench.model.canCheckAgain)
  }

  /// Returns when a check that follows from the look is over.
  private func look(_ bench: HealthBench) async {
    await bench.looks.again()
    await until { !bench.model.isChecking }
  }

  @Test func aSecondCheckJoinsTheOneUnderWay() async {
    let bench = HealthBench()
    async let first: Void = bench.model.check()
    async let second: Void = bench.model.check()
    _ = await (first, second)
    #expect(bench.installer.calls == [.check])
  }

  @Test func aCheckUnderWayKeepsTheStateThatIsShown() async {
    let bench = HealthBench()
    await bench.model.check()
    bench.installer.set { $0.checkNeverEnds = true }
    Task { await bench.model.check() }
    await until { bench.model.isChecking }
    #expect(bench.model.isChecking)
    #expect(bench.model.status == .known(.recording))
  }

  @Test func aChangeInTheSpoolIsShownWithoutAskingOpencode() async {
    let bench = HealthBench()
    await bench.model.check()
    let following = Task { await bench.model.follow() }
    bench.spool.value = SpoolStatus(folder: .notWritable, liveServerWriters: 0)
    bench.activity.stored()
    await until { bench.model.status == .known(.spoolFolder(.notWritable)) }
    #expect(bench.model.status == .known(.spoolFolder(.notWritable)))
    #expect(bench.installer.calls == [.check])
    following.cancel()
  }
}
