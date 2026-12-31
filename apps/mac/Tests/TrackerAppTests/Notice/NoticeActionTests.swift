import Testing
import TrackerConfig

@testable import TrackerApp

@MainActor @Suite struct NoticeActionTests {
  private let bench = NoticeBench()
  private var config: FakeConfigService { bench.config }
  private let writeFailed = Banner(
    explanation: Explanation(text: "The file could not be written. Check that the folder can be written."),
    isError: true)
  private nonisolated static let thrown = Banner(
    explanation: Explanation(text: "Something went wrong.", technical: "the store is locked"), isError: true)

  private func holdRestore(failing error: SampleError? = nil) -> SharedValue<Bool> {
    let isHeld = SharedValue(true)
    config.set {
      $0.restoreFile = {
        while isHeld.value { try await Task.sleep(for: .milliseconds(5)) }
        if let error { throw error }
        return .restored(.version)
      }
    }
    return isHeld
  }

  @Test func tryingAFailedStartAgainStartsTheService() async {
    await bench.failStart()
    let model = bench.model(showing: .sample())
    await model.act(.tryStart)
    #expect(config.calls == [.start, .start])
    #expect(model.line == nil && model.banner == nil)
  }

  @Test(arguments: [
    (ConfigOverview.sample(lookProblem: .storeFailed), NoticeWords.Action.tryLook, FakeConfigService.Call.look),
    (.invalid(), .restore(.broken), .restoreFile(replacing: .broken)),
    (.invalid(versionInForce: nil), .replaceWithStarter(.broken), .restoreFile(replacing: .broken)),
    (.sample(fileWriteFailed: true), .writeAgain, .restoreFile(replacing: nil)),
  ])
  func eachActionCallsItsFunctionOnce(
    overview: ConfigOverview, action: NoticeWords.Action, call: FakeConfigService.Call
  ) async {
    let model = bench.model(showing: overview)
    await model.act(action)
    #expect(config.calls == [call] && bench.fileShown.value == 0)
    #expect(model.banner == nil && !model.isActing)
  }

  @Test func showingTheFileOfAConflictCallsNothingOfTheService() async {
    let model = bench.model(showing: .conflict())
    await model.act(.showFile)
    #expect(bench.fileShown.value == 1 && config.calls.isEmpty)
  }

  @Test func whileOneActionRunsNoOtherBegins() async {
    let isHeld = holdRestore()
    let model = bench.model(showing: .invalid())
    let first = Task { await model.act(.restore(.broken)) }
    await until { config.calls == [.restoreFile(replacing: .broken)] }
    #expect(model.isActing)
    await model.act(.restore(.broken))
    #expect(config.calls == [.restoreFile(replacing: .broken)] && model.isActing)
    isHeld.value = false
    await first.value
    #expect(!model.isActing)
  }

  @Test(arguments: NoticeWords.Action.samples)
  func anActionThatNoLongerShowsCallsNothing(action: NoticeWords.Action) async {
    let model = bench.model()
    await model.act(action)
    for overview in [
      ConfigOverview.sample(), .noticed(), .conflict(), .invalid(), .invalid(versionInForce: nil),
      .sample(fileWriteFailed: true), .sample(lookProblem: .storeFailed),
    ] {
      model.took(overview)
      if model.words?.action != action { await model.act(action) }
    }
    #expect(config.calls.isEmpty && bench.fileShown.value == 0)
  }

  @Test func aRestorePressedAfterAConflictCameWritesNothing() async {
    let model = bench.model(showing: .invalid())
    #expect(model.words?.action == .restore(.broken))
    model.took(.conflict())
    await model.act(.restore(.broken))
    #expect(config.calls.isEmpty)
  }

  @Test(arguments: [
    (ConfigOverview.sample(lookProblem: .storeFailed), NoticeWords.Action.tryLook),
    (.invalid(), .restore(.broken)),
    (.invalid(versionInForce: nil), .replaceWithStarter(.broken)),
    (.sample(fileWriteFailed: true), .writeAgain),
  ])
  func aCallThatThrowsIsSaidUntilTheNextActionOrTheClosing(
    overview: ConfigOverview, action: NoticeWords.Action
  ) async {
    config.overview = overview
    config.set {
      $0.look = { throw SampleError("the store is locked") }
      $0.restoreFile = { throw SampleError("the store is locked") }
    }
    let model = bench.model(isPopoverOpen: true, showing: overview)
    let line = model.line
    await model.act(action)
    #expect(model.banner == Self.thrown && model.line == line)
    #expect(bench.reported.value == [SampleError("the store is locked")])
    model.popoverClosed()
    #expect(model.banner == nil)

    model.popoverOpened()
    await model.act(action)
    #expect(model.banner == Self.thrown)
    config.set {
      $0.look = {}
      $0.restoreFile = { .restored(.version) }
    }
    config.overview = .sample()
    await model.act(action)
    #expect(model.banner == nil)
  }

  @Test func aFailureAfterTheClosingShowsForOneOpening() async {
    let isHeld = holdRestore(failing: SampleError("the store is locked"))
    let model = bench.model(isPopoverOpen: true, showing: .invalid())
    let acting = Task { await model.act(.restore(.broken)) }
    await until { config.calls == [.restoreFile(replacing: .broken)] }
    model.popoverClosed()
    isHeld.value = false
    await acting.value
    model.popoverClosed()
    #expect(model.banner == Self.thrown)
    model.popoverOpened()
    #expect(model.banner == Self.thrown)
    model.popoverClosed()
    #expect(model.banner == nil)
  }

  @Test(arguments: [
    (ConfigOverview.invalid(), NoticeWords.Action.restore(.broken)),
    (.invalid(versionInForce: nil), .replaceWithStarter(.broken)),
    (.sample(fileWriteFailed: true), .writeAgain),
  ])
  func aWriteThatFailedWithoutAnErrorIsSaid(overview: ConfigOverview, action: NoticeWords.Action) async {
    let model = bench.model(isPopoverOpen: true, showing: overview)
    config.overview = .sample(fileWriteFailed: true)
    config.set { $0.restoreFile = { .writeFailed } }
    await model.act(action)
    #expect(model.banner == writeFailed && model.line == .writeFailed && model.showsDot)
    config.overview = .sample()
    config.set { $0.restoreFile = { .restored(.version) } }
    await model.act(.writeAgain)
    #expect(model.banner == nil && model.line == nil && !model.showsDot)
  }

  @Test func aRestoreThatWroteNothingShowsNoFailureOfAnEarlierWrite() async {
    let newer = ConfigOverview.sample(state: .invalid, issues: [.sample(line: 14)], fileWriteFailed: true)
    config.overview = newer
    config.set { $0.restoreFile = { .fileChanged } }
    let model = bench.model(isPopoverOpen: true, showing: .invalid())
    await model.act(.restore(.broken))
    #expect(config.calls == [.restoreFile(replacing: .broken)])
    #expect(
      model.banner?.explanation.text == "The file changed before it was restored. Nothing was restored.")
    #expect(model.words?.issue == "Line 14: The rate is not an amount.")
  }

  @Test func aRestoreIsOfferedOnlyForTheFileThatShowedAtTheOpening() async {
    let model = bench.model(isPopoverOpen: true, showing: .invalid(file: .older))
    #expect(model.words?.action == .restore(.older))
    model.took(.invalid())
    await model.act(.restore(.older))
    await model.act(.restore(.broken))
    #expect(config.calls.isEmpty && model.words?.action == nil && model.words?.issue != nil)
    model.popoverClosed()
    model.popoverOpened()
    await model.act(.restore(.broken))
    #expect(config.calls == [.restoreFile(replacing: .broken)])
  }

  @Test func aBannerGoesWithItsLine() async {
    let failed = ConfigOverview.sample(fileWriteFailed: true)
    let model = bench.model(isPopoverOpen: true, showing: failed)
    config.overview = failed
    config.set { $0.restoreFile = { .writeFailed } }
    await model.act(.writeAgain)
    model.took(failed)
    #expect(model.banner == writeFailed)
    model.took(.noticed())
    #expect(model.words?.text == "Configuration changed" && model.banner == nil)
    model.took(failed)
    #expect(model.banner == nil)
  }

  @Test func theBannerOfALookStaysWhileTheFileCannotBeRead() async {
    config.set { $0.look = { throw SampleError("the store is locked") } }
    let model = bench.model(isPopoverOpen: true, showing: .sample(lookProblem: .fileKeepsChanging))
    await model.act(.tryLook)
    model.took(.sample(lookProblem: .storeFailed))
    #expect(model.banner == Self.thrown)
    model.took(.invalid())
    #expect(model.banner == nil)
  }

  @Test func aFailureOfALineThatIsGoneIsOnlyReported() async {
    let isHeld = holdRestore(failing: SampleError("the store is locked"))
    let model = bench.model(isPopoverOpen: true, showing: .invalid())
    let acting = Task { await model.act(.restore(.broken)) }
    await until { config.calls == [.restoreFile(replacing: .broken)] }
    model.took(.noticed())
    isHeld.value = false
    await acting.value
    #expect(model.banner == nil && bench.reported.value == [SampleError("the store is locked")])
  }
}
