import Testing
import TrackerConfig

@testable import TrackerApp

@MainActor @Suite struct NoticeShownTests {
  private let bench = NoticeBench()
  private var mark: NoticeMark { bench.mark }

  private nonisolated static let linesAboveANotice: [ConfigOverview] = [
    .noticed(lookProblem: .storeFailed), .noticed(state: .conflict), .noticed(state: .invalid),
    .noticed(fileWriteFailed: true),
  ]

  @Test func openingThePopoverOnTheNoticeTakesTheDotAway() {
    let model = bench.model()
    bench.follow(.noticed(), model)
    #expect(mark.isUnseen && model.dot == .configurationChanged)
    model.popoverOpened()
    #expect(!mark.isUnseen && model.dot == nil && model.line == .notice)
  }

  @Test func aNoticeThatComesWhileThePopoverIsOpenIsShown() {
    let model = bench.model()
    model.popoverOpened()
    bench.follow(.noticed(), model)
    #expect(!mark.isUnseen && !model.showsDot)
    model.popoverClosed()
    bench.follow(.noticed(3), model)
    #expect(mark.isUnseen && model.showsDot)
  }

  @Test func aModelMadeWithThePopoverOpenShowsItsFirstNotice() {
    let model = bench.model(isPopoverOpen: true)
    bench.follow(.noticed(), model)
    #expect(!mark.isUnseen && !model.showsDot)
  }

  @Test(arguments: linesAboveANotice)
  func aLineAboveTheNoticeKeepsItUnseenUntilTheNoticeShows(overview: ConfigOverview) {
    let model = bench.model()
    bench.follow(overview, model)
    model.popoverOpened()
    #expect(mark.isUnseen && model.dot == .needsOwner)
    model.popoverClosed()
    #expect(mark.isUnseen)
    model.popoverOpened()
    bench.follow(.noticed(), model)
    #expect(!mark.isUnseen && !model.showsDot)
  }

  @Test func aStartThatSucceedsWhileThePopoverIsOpenShowsTheNoticeBelowIt() async {
    await bench.failStart()
    let model = bench.model()
    bench.follow(.noticed(), model)
    model.popoverOpened()
    #expect(mark.isUnseen && model.showsDot)
    await bench.start.start()
    await until { !mark.isUnseen }
    #expect(!mark.isUnseen && !model.showsDot)
  }

  @Test func aStartThatSucceedsWhileThePopoverIsClosedLeavesTheNoticeUnseen() async {
    await bench.failStart()
    let model = bench.model()
    bench.follow(.noticed(), model)
    model.popoverOpened()
    model.popoverClosed()
    await bench.start.start()
    await Task {}.value
    #expect(mark.isUnseen && model.showsDot)
  }

  @Test func theModelTellsTheMarkOfNoNoticeItself() {
    let model = bench.model(isPopoverOpen: true, showing: .noticed())
    #expect(model.line == .notice && mark.version == nil)
  }

  @Test(arguments: [
    ConfigOverview.sample(lookProblem: .storeFailed), .conflict(), .invalid(), .invalid(versionInForce: nil),
    .sample(fileWriteFailed: true),
  ])
  func theDotShowsWhileALineNeedsTheOwner(overview: ConfigOverview) {
    let model = bench.model(isPopoverOpen: true, showing: overview)
    #expect(model.line?.needsOwner == true && model.showsDot && !mark.isUnseen)
    model.popoverClosed()
    #expect(model.showsDot)
    model.took(.sample())
    #expect(!model.showsDot)
  }

  @Test func theDotShowsWhileTheStartHasFailed() async {
    await bench.failStart()
    let model = bench.model(showing: .sample())
    #expect(model.showsDot)
    await bench.start.start()
    #expect(!model.showsDot)
  }
}
