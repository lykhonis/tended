import AppKit
import Synchronization
import Testing
import TrackerConfig
import TrackerCore
import TrackerStore
import TrackerTestSupport

@testable import TrackerApp

@MainActor @Suite struct AppModelTests {
  private let bench = HealthBench()
  private let steps = SharedValue<[String]>([])
  /// The part that ends by itself, without an error.
  private let ending = SharedValue<String?>(nil)
  private let config = FakeConfigService()
  private let importer = FakeHistoryImporter()
  private let wakes = AsyncStream.makeStream(of: Void.self)

  private func part(_ name: String, failing error: SampleError? = nil) -> @Sendable () async throws -> Void {
    { [steps, ending] in
      steps.update { $0.append("\(name) runs") }
      if ending.value == name { return }
      if let error { throw error }
      while !Task.isCancelled { try? await Task.sleep(for: .seconds(600)) }
      // Something the part still has to do after it was cancelled.
      await Task { try? await Task.sleep(for: .milliseconds(50)) }.value
      steps.update { $0.append("\(name) stopped") }
    }
  }

  private func model(
    reader: SampleError? = nil, config: (any ConfigServing)? = nil,
    menuBar: MenuBarParts = MenuBarFakes(reducesMotion: true).parts, open: @escaping @Sendable () throws -> Void = {}
  ) -> AppModel {
    let services = AppServices.sample(
      bench, config: config ?? self.config, importer: importer, readSpool: part("reader", failing: reader),
      watchPresence: part("monitor"))
    let now: @Sendable () -> Int64 = { [now = bench.now] in now.value }
    return AppModel(
      name: "Tended Dev", paths: AppPaths(bundleName: "Tended Dev", homeDirectory: "/Users/sample"),
      build: BuildMode(isDebug: true, isInSandbox: false),
      login: LoginItemModel(service: NoLoginItem(), isAvailable: false), preferences: MemoryPreferences(),
      menuBar: menuBar, wakes: wakes.stream, now: now
    ) {
      try open()
      return services
    }
  }

  @Test func startingRunsBothPartsAndChecks() async {
    let model = model()
    #expect(model.overview.indicator == .checking)
    await model.start()
    await until { model.overview.indicator == .recording && steps.value.count == 2 }
    #expect(model.overview.indicator == .recording)
    #expect(Set(steps.value) == ["reader runs", "monitor runs"])
    #expect(bench.installer.calls == [.check])
    await model.stop()
  }

  @Test func openingThePopoverReadsTheRecordsThenChecksTheInstallation() async {
    // 15 January 2026, 23:50 UTC.
    bench.now.value = 1_768_521_000_000
    bench.store.inputMinutes.withLock { $0 = [1_768_521_000_000 - 3_600_000 * 36] }
    let model = model()
    await model.start()
    await until { model.overview.indicator == .recording }
    let reads = bench.store.queries.withLock { $0.count }

    bench.now.value += 86_400_000
    bench.installer.set { $0.checkNeverEnds = true }
    let opened = Task { await model.popoverOpened() }
    await until { bench.installer.calls.count == 2 }
    #expect(bench.installer.calls == [.check, .check])
    let ranges = bench.store.queries.withLock { $0.dropFirst(reads).compactMap(\.range) }
    #expect(ranges.count == 2 && ranges.allSatisfy { $0.start <= bench.now.value && bench.now.value < $0.end })
    opened.cancel()
    await model.stop()
  }

  @Test func theMenuBarWarnsWhileStoringFailsAndWithoutADatabase() async {
    let model = model()
    #expect(model.menuBarIndicator == .checking)
    await model.start()
    await until { model.menuBarIndicator == .recording }
    #expect(model.menuBarIndicator == .recording)
    bench.activity.failed(SampleError("database is locked"), .presence(.storage))
    await until { model.menuBarIndicator == .notRecording }
    #expect(model.menuBarIndicator == .notRecording)
    #expect(model.overview.title == "Recording")
    await model.stop()

    let closed = self.model { throw SampleError("the file is not a database") }
    await closed.start()
    #expect(closed.menuBarIndicator == .notRecording)
  }

  private func reads(of kind: ObservationKind) -> Int {
    bench.store.queries.withLock { $0.filter { $0.kinds?.contains(kind.rawValue) ?? false }.count }
  }

  private func sessionReads() -> Int { reads(of: .runStarted) }

  // Changes are followed one by one, so a read for the second tells that all before it are handled.
  private func storeAChangeAndWaitUntilItIsHandled() async {
    for _ in 1...2 {
      let before = reads(of: .inputMinute)
      bench.activity.stored()
      await until { reads(of: .inputMinute) > before }
      #expect(reads(of: .inputMinute) > before)
    }
  }

  @Test func theSessionsAreReadOnlyWhileThePopoverIsOpen() async {
    let model = model()
    await model.start()
    await until { model.overview.indicator == .recording }
    await storeAChangeAndWaitUntilItIsHandled()
    #expect(sessionReads() == 0)

    await model.popoverOpened()
    await storeAChangeAndWaitUntilItIsHandled()
    let readsWhileOpen = sessionReads()
    await storeAChangeAndWaitUntilItIsHandled()
    #expect(sessionReads() > readsWhileOpen)

    model.popoverClosed()
    await storeAChangeAndWaitUntilItIsHandled()
    let readsOnceClosed = sessionReads()
    await storeAChangeAndWaitUntilItIsHandled()
    #expect(sessionReads() == readsOnceClosed)
    await model.stop()
  }

  @Test func aReadThatWaitsWhenThePopoverClosesDoesNotStart() async {
    let model = model()
    await model.start()
    await model.popoverOpened()
    let reads = sessionReads()
    bench.store.runReadsAreHeld.value = true
    bench.activity.stored()
    await until { sessionReads() == reads + 1 }
    bench.activity.stored()
    let waiting = Task { await model.refresh() }
    let healthReads = bench.store.queries.withLock { $0.count }
    await until { bench.store.queries.withLock { $0.count } > healthReads }
    model.popoverClosed()
    bench.store.runReadsAreHeld.value = false
    await waiting.value
    await storeAChangeAndWaitUntilItIsHandled()
    #expect(sessionReads() == reads + 1)
    await model.stop()
  }

  @Test func aPopoverThatOpenedBeforeTheStartGetsTheSessionsOnceTheAppRuns() async {
    let model = model()
    await model.popoverOpened()
    #expect(model.sessions == nil)
    await model.start()
    await until { model.sessions?.list != nil }
    #expect(model.sessions?.list != nil)
    await model.stop()
  }

  @Test func aSecondSignThatThePopoverOpenedReadsNothingAgain() async {
    let model = model()
    await model.start()
    await model.popoverOpened()
    let reads = sessionReads()
    await model.popoverOpened()
    #expect(sessionReads() == reads)
    model.popoverClosed()
    await model.popoverOpened()
    #expect(sessionReads() == reads + 1)
    await model.stop()
  }

  @Test func stoppingWaitsForBothParts() async {
    let model = model()
    await model.start()
    await until { steps.value.count == 2 }
    await model.stop()
    #expect(Set(steps.value.suffix(2)) == ["reader stopped", "monitor stopped"])
  }

  @Test func aStoreThatCannotBeOpenedShowsTheErrorAndRecordsNothing() async {
    let model = model { throw SampleError("the file is not a database") }
    await model.start()
    guard case .failed(let summary) = model.phase else {
      Issue.record("the start did not fail")
      return
    }
    #expect(summary.detail?.technical == "the file is not a database")
    #expect(model.overview.problem == Overview.Problem(text: "The records could not be opened", action: .details))
    #expect(model.overview.indicator == .notRecording)
    #expect(steps.value.isEmpty)
    #expect(bench.installer.calls.isEmpty)
    await model.stop()
  }

  @Test func aDatabaseOfALaterVersionAsksForAnUpdateOfTheApp() async {
    let model = model { throw NewerDatabaseError() }
    await model.start()
    #expect(model.overview.problem == Overview.Problem(text: "Update the app", action: .details))
    guard case .failed(let summary) = model.phase else {
      Issue.record("the start did not fail")
      return
    }
    #expect(
      summary.detail
        == Explanation(
          text: "A newer version of the app has changed the records. Nothing is recorded until this one is updated."))
    #expect(steps.value.isEmpty)
    await model.stop()
  }

  @Test func aPartThatEndsWithAnErrorIsShownAndTheOtherGoesOn() async {
    let model = model(reader: SampleError("cannot watch"))
    await model.start()
    await until { !bench.activity.failures.isEmpty && steps.value.count == 2 }
    #expect(bench.activity.failures.map(\.technical) == ["cannot watch"])
    #expect(steps.value.contains("monitor runs"))
    await model.stop()
    #expect(steps.value.contains("monitor stopped"))
  }

  @Test(arguments: ["reader", "monitor"])
  func aPartThatEndsByItselfIsShown(part: String) async {
    ending.value = part
    let model = model()
    await model.start()
    // The menu bar warns already while the first check runs, and a problem is told only after it.
    await until { model.overview.problem != nil }
    #expect(model.menuBarIndicator == .notRecording)
    #expect(model.overview.problem?.text.hasSuffix("Quit and open the app again.") == true)
    await model.stop()
    #expect(bench.activity.failures.count == 1)
  }

  /// macOS keeps the pane alive behind the one that is shown, and tells it that the window came to the front.
  @Test func whatIsMissingIsSeenOnlyWhileItsPaneIsShown() async {
    let model = model()
    await model.start()
    await until { model.overview.indicator == .recording }
    bench.store.health.withLock { $0 = .success(.sample(dropped: [.writeFailed: 3])) }
    await model.refresh()
    #expect(model.overview.problem?.action == .review)
    model.settings.pane = .general
    await model.recordingPaneSeen()
    #expect(model.overview.problem?.action == .review)
    model.settings.pane = .recording
    await model.recordingPaneSeen()
    #expect(model.overview.problem == nil)
    await model.stop()
  }

  @Test func theRunningAppIsThereOnceTheServicesAreOpen() async throws {
    let model = model()
    #expect(model.running == nil)
    await model.start()
    guard case .running = model.phase else {
      Issue.record("the app does not run")
      return
    }
    let running = try #require(model.running)
    #expect(running.services.config as? FakeConfigService === config)
    await until { config.calls == [.start] }
    #expect(config.calls == [.start] && config.streamCount == 1)
    #expect(running.configStart.failure == nil)
    await model.stop()
    #expect(importer.calls == [.stop])
  }

  @Test func theLineOfAnImportIsOneValueForTheRunningApp() async throws {
    let model = model()
    #expect(model.importLine == nil)
    await model.start()
    let line = try #require(model.importLine)
    for _ in 0..<2 {
      await model.popoverOpened()
      #expect(model.importLine === line)
      model.popoverClosed()
    }
    await model.stop()
  }

  @Test func withoutADatabaseThereIsNoRunningApp() async {
    let model = model { throw SampleError("the file is not a database") }
    await model.start()
    #expect(model.running == nil && model.importLine == nil && model.configNotice == nil)
    #expect(config.calls.isEmpty && config.streamCount == 0)
    await model.stop()
  }

  @Test func aConfigurationThatIsStillLoadingHoldsNothingUp() async {
    let isHeld = SharedValue(true)
    config.set { $0.start = { while isHeld.value { try await Task.sleep(for: .milliseconds(5)) } } }
    let model = model()
    let starting = Task { await model.start() }
    await until { steps.value.count == 2 && config.calls == [.start] }
    #expect(Set(steps.value) == ["reader runs", "monitor runs"])
    #expect(config.calls == [.start])
    isHeld.value = false
    await starting.value
    await model.stop()
  }

  @Test func aConfigurationThatCannotBeLoadedLeavesTheRecordingRunning() async throws {
    config.set { $0.start = { throw SampleError("the folder cannot be written") } }
    let model = model()
    await model.start()
    let start = try #require(model.running).configStart
    await until { start.failure != nil && steps.value.count == 2 }
    #expect(
      start.failure
        == Explanation(text: "The configuration could not be loaded.", technical: "the folder cannot be written"))
    #expect(Set(steps.value) == ["reader runs", "monitor runs"])
    guard case .running = model.phase else {
      Issue.record("the app does not run")
      return
    }
    config.set { $0.start = {} }
    await start.start()
    #expect(start.failure == nil)
    await model.stop()
  }

  @Test func afterAWakeTheConfigurationIsLookedAt() async {
    let model = model()
    await model.start()
    await until { config.calls == [.start] }
    config.set { $0.look = { throw SampleError("the store cannot be read") } }
    wakes.continuation.yield()
    await until { config.calls.count == 2 }
    #expect(config.calls == [.start, .look])
    config.set { $0.look = {} }
    wakes.continuation.yield()
    await until { config.calls.count == 3 }
    #expect(config.calls == [.start, .look, .look])
    #expect(steps.value.count == 2 && bench.activity.failures.isEmpty)
    await model.stop()
    #expect(Set(steps.value.suffix(2)) == ["reader stopped", "monitor stopped"])
  }

  @Test func afterAStartThatFailedAWakeStartsAgain() async throws {
    config.set { $0.start = { throw SampleError("the folder cannot be written") } }
    let model = model()
    await model.start()
    let start = try #require(model.running).configStart
    await until { start.failure != nil }
    wakes.continuation.yield()
    await until { config.calls.count == 2 }
    #expect(config.calls == [.start, .start])
    config.set { $0.start = {} }
    wakes.continuation.yield()
    await until { start.failure == nil }
    wakes.continuation.yield()
    await until { config.calls.count == 4 }
    #expect(config.calls == [.start, .start, .start, .look])
    await model.stop()
  }

  @Test func aWakeDuringTheStartWaitsForItsEnd() async throws {
    let isHeld = SharedValue(true)
    config.set { $0.start = { while isHeld.value { try await Task.sleep(for: .milliseconds(5)) } } }
    let model = model()
    let starting = Task { await model.start() }
    await until { config.calls == [.start] }
    wakes.continuation.yield()
    try await Task.sleep(for: .milliseconds(50))
    #expect(config.calls == [.start])
    isHeld.value = false
    await starting.value
    await until { config.calls.count == 2 }
    #expect(config.calls == [.start, .look])
    await model.stop()
  }

  @Test func aFolderThatCanBeMadeLaterIsLoadedAfterAWake() async throws {
    try await withTemporaryFolder { folder in
      let obstacle = "\(folder)/home"
      try Data().write(to: URL(filePath: obstacle))
      let service = try ConfigService.real(in: folder)
      let model = model(config: service)
      await model.start()
      let start = try #require(model.running).configStart
      await until { start.failure != nil }
      #expect(start.failure != nil)
      #expect(await service.overview.versionInForce == nil)
      try FileManager.default.removeItem(atPath: obstacle)
      wakes.continuation.yield()
      await until { start.failure == nil }
      #expect(start.failure == nil)
      #expect(await service.overview.versionInForce == 1)
      let store = ConfigStore(database: try TrackerDatabase(path: "\(folder)/tracker.sqlite"))
      #expect(try store.configHistory().inForce?.version == 1)
      #expect(FileManager.default.fileExists(atPath: "\(obstacle)/config/config.yaml"))
      await model.stop()
    }
  }

  private func overview(notice version: Int?) -> ConfigOverview {
    .sample(
      notice: version.map {
        ConfigNotice(version: $0, changes: [], appliesFrom: "2026-01-15", undoLeavesStarter: false)
      })
  }

  private func started(_ model: AppModel) async throws -> NoticeMark {
    await model.start()
    await until { config.calls == [.start] }
    return try #require(model.running).notice
  }

  private func show(notice version: Int, to mark: NoticeMark) async {
    config.overview = overview(notice: nil)
    await until { mark.version == nil }
    config.overview = overview(notice: version)
    await until { mark.version == version }
    #expect(mark.version == version)
  }

  @Test func aNoticeAfterTheStartIsUnseenUntilItIsShownOrGoes() async throws {
    let model = model()
    let mark = try await started(model)
    #expect(!mark.isUnseen)
    config.overview = overview(notice: 2)
    await until { mark.isUnseen }
    #expect(mark.isUnseen)
    mark.shown(version: 2)
    #expect(!mark.isUnseen)
    config.overview = overview(notice: 3)
    await until { mark.isUnseen }
    #expect(mark.isUnseen)
    config.overview = overview(notice: nil)
    await until { !mark.isUnseen }
    #expect(!mark.isUnseen)
    await model.stop()
  }

  @Test(arguments: [false, true])
  func aNoticeOfTheStartIsUnseen(fromTheFirstLook: Bool) async throws {
    let first = overview(notice: 2)
    if fromTheFirstLook {
      config.set { [config] in $0.start = { config.overview = first } }
    } else {
      config.overview = first
    }
    let model = model()
    let mark = try await started(model)
    await until { mark.isUnseen }
    #expect(mark.isUnseen)
    await model.stop()
  }

  @Test func theSameNoticeAgainStaysSeen() async throws {
    let model = model()
    let mark = try await started(model)
    await show(notice: 2, to: mark)
    mark.shown(version: 2)
    await show(notice: 2, to: mark)
    #expect(!mark.isUnseen)
    await model.stop()
  }

  @Test(arguments: [false, true])
  func theNoticeAfterAnUndoStaysSeen(wasShown: Bool) async throws {
    let model = model()
    let mark = try await started(model)
    await show(notice: 3, to: mark)
    if wasShown { mark.shown(version: 3) }
    await show(notice: 5, to: mark)
    mark.shown(version: 3)
    #expect(mark.isUnseen)
    mark.shown(version: 5)
    await show(notice: 3, to: mark)
    #expect(!mark.isUnseen)
    await model.stop()
  }

  @Test func afterTheStopNothingFollowsTheConfiguration() async throws {
    let model = model()
    let mark = try await started(model)
    await model.stop()
    config.overview = overview(notice: 2)
    wakes.continuation.yield()
    try await Task.sleep(for: .milliseconds(50))
    #expect(!mark.isUnseen && !showsDot(model))
    #expect(config.calls == [.start])
  }

  private func recordRun(_ data: ObservationData, secondsAgo: Int64) {
    let at = bench.now.value - secondsAgo * 1000
    bench.store.recorded.withLock {
      $0.append(Observation(id: "run-\($0.count)", source: .server, at: at, sessionID: "ses-a", data: data))
    }
  }

  private func startedWithARunningSession(_ fakes: MenuBarFakes) async -> AppModel {
    recordRun(.runStarted, secondsAgo: 60)
    let model = model(menuBar: fakes.parts)
    await model.start()
    await until { fakes.ticker.isTicking }
    #expect(fakes.ticker.isTicking)
    return model
  }

  private func expectTicking(_ isTicking: Bool, _ fakes: MenuBarFakes) async {
    await until { fakes.ticker.isTicking == isTicking }
    #expect(fakes.ticker.isTicking == isTicking)
  }

  @Test func theSymbolTicksWithoutAnOpenedPopoverUntilTheRunHasEnded() async {
    let fakes = MenuBarFakes()
    let model = await startedWithARunningSession(fakes)
    #expect(sessionReads() == 1 && model.sessions?.agentWorks == true)
    recordRun(.runEnded(outcome: .succeeded), secondsAgo: 0)
    bench.activity.stored()
    await fakes.wait.end(MenuBarMotion.readSpacing)
    await expectTicking(false, fakes)
    await model.stop()
  }

  @Test func theSymbolStandsWhileThePopoverIsOpen() async {
    let fakes = MenuBarFakes()
    let model = await startedWithARunningSession(fakes)
    await model.popoverOpened()
    await expectTicking(false, fakes)
    model.popoverClosed()
    await expectTicking(true, fakes)
    await model.stop()
  }

  @Test func theSwitchAndReduceMotionStopTheSymbol() async {
    let fakes = MenuBarFakes()
    let model = await startedWithARunningSession(fakes)
    model.menuBar.animates = false
    await expectTicking(false, fakes)
    model.menuBar.animates = true
    await expectTicking(true, fakes)
    fakes.reduceMotion.isOn = true
    await expectTicking(false, fakes)
    await model.stop()
  }

  @Test func theSymbolStandsAndNoSessionIsReadWhileNothingIsRecorded() async {
    bench.spool.value = SpoolStatus(folder: .ok, liveServerWriters: 0)
    recordRun(.runStarted, secondsAgo: 60)
    let fakes = MenuBarFakes()
    let model = model(menuBar: fakes.parts)
    await model.start()
    await until { model.menuBarIndicator != .checking }
    #expect(model.menuBarIndicator != .checking && model.menuBarIndicator != .recording)
    await storeAChangeAndWaitUntilItIsHandled()
    #expect(!fakes.ticker.calls.contains(.start) && sessionReads() == 0)
    await model.stop()
  }

  @Test func afterTheStopTheSymbolStandsAndNoSessionIsRead() async throws {
    let fakes = MenuBarFakes()
    let model = await startedWithARunningSession(fakes)
    await fakes.wait.end(MenuBarMotion.readSpacing)
    await model.stop()
    #expect(!fakes.ticker.isTicking)
    let reads = sessionReads()
    bench.activity.stored()
    try await Task.sleep(for: .milliseconds(50))
    #expect(sessionReads() == reads && !fakes.ticker.isTicking)
  }

  private func showsDot(_ model: AppModel) -> Bool { model.configNotice?.showsDot ?? false }

  @Test(arguments: [
    ConfigOverview.sample(lookProblem: .storeFailed), .sample(lookProblem: .fileKeepsChanging),
    .sample(state: .conflict), .sample(state: .invalid), .sample(state: .invalid, versionInForce: nil),
    .sample(fileWriteFailed: true),
  ])
  func theDotShowsWhileTheConfigurationNeedsTheOwner(overview: ConfigOverview) async throws {
    let model = model()
    let mark = try await started(model)
    #expect(!showsDot(model))
    config.overview = overview
    await until { showsDot(model) }
    #expect(showsDot(model) && !mark.isUnseen)
    config.overview = .sample()
    await until { !showsDot(model) }
    #expect(!showsDot(model))
    await model.stop()
  }

  @Test func theDotShowsWhileTheStartHasFailed() async throws {
    config.set { $0.start = { throw SampleError("the folder cannot be written") } }
    let model = model()
    await model.start()
    await until { showsDot(model) }
    #expect(showsDot(model))
    config.set { $0.start = {} }
    try await #require(model.running).configStart.start()
    #expect(!showsDot(model))
    await model.stop()
  }

  @Test func theDotShowsUntilTheNoticeIsShown() async throws {
    let model = model()
    let mark = try await started(model)
    await show(notice: 2, to: mark)
    #expect(showsDot(model))
    mark.shown(version: 2)
    #expect(!showsDot(model))
    await show(notice: 3, to: mark)
    #expect(showsDot(model))
    await model.stop()
  }

  @Test func theDotGoesByTheLineAndTheMarkAlone() async throws {
    let model = model()
    let mark = try await started(model)
    let notice = overview(notice: 2)
    for shown in [
      notice, .sample(state: .conflict), .sample(), .sample(notice: notice.notice, fileWriteFailed: true),
      .sample(state: .missing), .sample(state: .invalid), .sample(), .sample(lookProblem: .storeFailed),
      overview(notice: nil),
    ] {
      config.overview = shown
      let line = ConfigLine.first(overview: shown, startFailed: false)
      let expected = line?.needsOwner == true || line == .notice
      await until { showsDot(model) == expected && mark.isUnseen == (shown.notice != nil) }
      #expect(showsDot(model) == expected, "\(shown)")
      #expect(mark.isUnseen == (shown.notice != nil))
    }
    await model.stop()
  }

  @Test func theLineOfTheConfigurationIsOneValueForTheRunningApp() async throws {
    let model = model()
    #expect(model.configNotice == nil)
    await model.start()
    let notice = try #require(model.configNotice)
    for _ in 0..<2 {
      await model.popoverOpened()
      #expect(model.configNotice === notice)
      model.popoverClosed()
    }
    await model.stop()
  }

  @Test func openingThePopoverShowsTheNoticeAndTakesTheDotAway() async throws {
    let model = model()
    let mark = try await started(model)
    await show(notice: 2, to: mark)
    #expect(showsDot(model))
    await model.popoverOpened()
    #expect(!showsDot(model) && model.configNotice?.line == .notice)
    model.popoverClosed()
    await show(notice: 3, to: mark)
    #expect(showsDot(model))
    await model.stop()
  }

  @Test func aPopoverThatOpenedBeforeTheStartShowsTheFirstNotice() async throws {
    let model = model()
    await model.popoverOpened()
    let mark = try await started(model)
    await show(notice: 2, to: mark)
    #expect(!showsDot(model) && model.configNotice?.line == .notice)
    await model.stop()
  }

  @Test func aBrokenFileKeepsTheDotAfterThePopoverWasOpened() async throws {
    let model = model()
    _ = try await started(model)
    config.overview = .sample(state: .invalid)
    await until { showsDot(model) }
    await model.popoverOpened()
    model.popoverClosed()
    #expect(showsDot(model))
    config.overview = .sample()
    await until { !showsDot(model) }
    #expect(!showsDot(model))
    await model.stop()
  }

  @Test func theSymbolStandsWhileABrokenFileShowsTheDot() async {
    let fakes = MenuBarFakes()
    let model = await startedWithARunningSession(fakes)
    config.overview = .sample(state: .invalid)
    await expectTicking(false, fakes)
    config.overview = .sample()
    await expectTicking(true, fakes)
    await model.stop()
  }

  @Test func theSymbolStandsUntilTheNoticeWasShown() async {
    let fakes = MenuBarFakes()
    let model = await startedWithARunningSession(fakes)
    config.overview = overview(notice: 2)
    await expectTicking(false, fakes)
    await model.popoverOpened()
    model.popoverClosed()
    await expectTicking(true, fakes)
    await model.stop()
  }

  @Test func everyStateOfTheMenuBarItemHasItsOwnSymbolAndName() {
    let all: [RecordingIndicator] = [.checking, .recording, .ready, .notRecording]
    #expect(Set(all.map(\.symbol)).count == all.count)
    #expect(Set(all.map(\.label)).count == all.count)
    #expect(Set(all.map(RecordingSign.bars)).count == all.count)
    #expect(all.map(\.label) == ["Checking", "Recording", "Ready", "Not recording"])
    for indicator in all {
      let contents = Repository.macApp.appending(
        path: "Assets/Symbols.xcassets/\(indicator.symbol).imageset/Contents.json")
      #expect(FileManager.default.fileExists(atPath: contents.path))
    }
  }

  @Test func anyFaultShowsAsNotRecording() async {
    for state in [PluginHealth.notInstalled, .notLoaded, .loadFailed(message: "no such export")] {
      let bench = HealthBench(state: state)
      await bench.model.check()
      #expect(RecordingIndicator(bench.model.status) == .notRecording)
    }
    #expect(RecordingIndicator(.unknown) == .notRecording)
    #expect(RecordingIndicator(.known(.notWriting)) == .notRecording)
    #expect(RecordingIndicator(.known(.recording)) == .recording)
  }
}

private struct NoLoginItem: LoginItemService {
  func status() -> LoginItemStatus { .off }
  func register() throws {}
  func unregister() throws {}
  func openSettings() {}
}
