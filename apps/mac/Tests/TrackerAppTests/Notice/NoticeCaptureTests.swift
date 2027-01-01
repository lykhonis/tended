import Testing
import TrackerConfig
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct NoticeCaptureTests {
  private let bench = NoticeBench()
  private let widened = ConfigOverview.sample(captureWidenings: [.windows(1)])
  private let widenedAndNoticed = ConfigOverview.sample(
    versionInForce: 6,
    notice: ConfigNotice(version: 6, changes: [.rate], appliesFrom: "2026-01-15", undoLeavesStarter: false),
    captureWidenings: [.site(5)])

  @Test func whileAChangeIsToBeReviewedTheLineHasNoWordsAndTheDotShows() {
    for _ in 0..<2 {
      let model = bench.model(showing: widened)
      #expect(model.line == .captureWidened && model.words == nil && model.shown == nil)
      #expect(model.dot == .needsOwner && model.showsDot)
      model.popoverOpened()
      model.popoverClosed()
      #expect(model.showsDot)
    }
  }

  @Test func theDotGoesWithTheReview() async throws {
    let model = bench.model(isPopoverOpen: true, showing: widened)
    bench.config.overview = widened
    bench.config.set { [config = bench.config] in $0.reviewCapture = { config.overview = .sample() } }
    model.captureReview.open()
    await model.captureReview.confirm(try #require(model.shownCaptureReview))
    model.took(bench.config.overview)
    #expect(bench.config.calls == [.reviewCapture(through: 1)])
    #expect(model.line == nil && !model.showsDot && model.shownCaptureReview == nil)
  }

  @Test func theNoticeWaitsUnseenBehindTheReview() {
    let model = bench.model()
    bench.follow(widenedAndNoticed, model)
    model.popoverOpened()
    #expect(model.line == .captureWidened && model.dot == .needsOwner)
    #expect(bench.mark.isUnseen)
    bench.follow(.noticed(6), model)
    #expect(model.line == .notice && !bench.mark.isUnseen && model.words?.action == .undoing(6))
  }

  @Test func anEarlierLineHidesTheReviewUntilItIsGone() {
    let model = bench.model(showing: .sample(fileWriteFailed: true, captureWidenings: [.windows(1)]))
    #expect(model.line == .writeFailed && model.shownCaptureReview == nil)
    model.took(widened)
    #expect(model.shownCaptureReview != nil)
  }

  @Test func whatWasTakenBackStaysAboveTheReview() async {
    let model = bench.model(isPopoverOpen: true, showing: .noticed(3))
    bench.config.overview = widened
    await model.act(.undoing(3))
    #expect(model.line == .captureWidened && model.shownCaptureReview != nil)
    #expect(model.takenBack != nil && model.shown?.takenBack != nil && model.shown?.words == nil)
  }
}
