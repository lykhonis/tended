import Testing
import TrackerConfig
import TrackerCore

@testable import TrackerApp

extension CaptureWidening {
  static func windows(_ version: Int) -> CaptureWidening {
    sample(version, path: "/capture/windows", before: "false", after: "true")
  }

  static func chromeTabs(_ version: Int) -> CaptureWidening {
    sample(version, path: "/capture/chromeTabs", before: "false", after: "true")
  }

  static func app(_ version: Int) -> CaptureWidening {
    sample(version, path: "/capture/excludedApps/com.example.chat", before: "com.example.chat", after: nil)
  }

  static func site(_ version: Int) -> CaptureWidening {
    sample(version, path: "/capture/excludedSites/bank.example", before: "bank.example", after: nil)
  }

  private static func sample(_ version: Int, path: String, before: String, after: String?) -> CaptureWidening {
    let change = ConfigChange(path: path, before: before, after: after)
    let acceptedAt = 1_768_521_000_000 + Int64(version) * 60_000
    guard let widening = CaptureWidening(version: version, acceptedAt: acceptedAt, change: change) else {
      preconditionFailure("\(change) widens nothing")
    }
    return widening
  }
}

@MainActor @Suite struct CaptureReviewModelTests {
  private let bench = NoticeBench()
  private var config: FakeConfigService { bench.config }

  private func notice(_ widenings: CaptureWidening...) -> NoticeModel {
    bench.model(isPopoverOpen: true, showing: .sample(captureWidenings: widenings))
  }

  @Test func withoutAWideningItHoldsNothing() {
    let notice = notice()
    #expect(notice.captureReview.shown == nil && notice.shownCaptureReview == nil)
  }

  @Test(arguments: [
    (CaptureWidening.windows(1), "Windows: switched on"), (.chromeTabs(1), "Chrome tabs: switched on"),
    (.app(1), "com.example.chat: no longer excluded"), (.site(1), "bank.example: no longer excluded"),
  ])
  func eachChangeIsSaidInWords(widening: CaptureWidening, words: String) {
    #expect(notice(widening).captureReview.shown?.lines.map(\.words) == [words])
  }

  @Test func eachChangeHasItsDateAndTimeTheOldestFirst() {
    let lines = notice(.site(5), .windows(7)).captureReview.shown?.lines
    #expect(lines?.map(\.words) == ["bank.example: no longer excluded", "Windows: switched on"])
    #expect(
      lines?.map(\.time) == [CaptureWidening.site(5), .windows(7)].map { NoticeBench.time.dayAndTime($0.acceptedAt) })
  }

  @Test(arguments: [(1, nil), (2, "2 changes"), (5, "5 changes")] as [(Int, String?)], [false, true])
  func moreThanOneChangeIsCounted(expected: (count: Int, words: String?), isOpen: Bool) {
    let widenings = (1...expected.count).map(CaptureWidening.windows)
    let notice = bench.model(isPopoverOpen: true, showing: .sample(captureWidenings: widenings))
    if isOpen { notice.captureReview.open() }
    #expect(notice.captureReview.shown?.count == expected.words)
  }

  @Test func theListAndTheLineChangeInTheSameTurn() {
    let notice = notice()
    for widenings in [[CaptureWidening.windows(1)], [], [.site(5), .windows(7)], []] {
      notice.took(.sample(captureWidenings: widenings))
      #expect((notice.line == .captureWidened) == !widenings.isEmpty)
      #expect((notice.captureReview.shown?.lines ?? []).count == widenings.count)
    }
  }

  @Test func okNamesTheHighestVersionThatWasShown() async throws {
    let notice = notice(.site(5), .windows(7))
    let review = notice.captureReview
    review.open()
    let drawn = try #require(review.shown)
    notice.took(.sample(captureWidenings: [.site(5), .windows(7), .app(8)]))
    #expect(review.shown?.isOpen == true && review.shown?.lines.count == 3)
    await review.confirm(drawn)
    #expect(config.calls == [.reviewCapture(through: 7)])
    await review.confirm(try #require(review.shown))
    #expect(config.calls == [.reviewCapture(through: 7), .reviewCapture(through: 8)])
  }

  @Test func aListThatIsNotOpenIsNotConfirmed() async throws {
    let review = notice(.site(5)).captureReview
    await review.confirm(try #require(review.shown))
    #expect(config.calls.isEmpty)
  }

  @Test func aReviewThatFailsLeavesTheLineWithABannerAndIsReported() async throws {
    let locked = SampleError("the store is locked")
    config.set { $0.reviewCapture = { throw locked } }
    let notice = notice(.site(5))
    notice.captureReview.open()
    await notice.captureReview.confirm(try #require(notice.captureReview.shown))
    #expect(notice.line == .captureWidened && notice.captureReview.shown?.isOpen == true)
    #expect(
      notice.captureReview.shown?.banner
        == Banner(
          explanation: Explanation(text: "Something went wrong.", technical: "the store is locked"), isError: true))
    #expect(bench.reported.value == [locked] && !notice.captureReview.isActing)
    config.set { $0.reviewCapture = {} }
    await notice.captureReview.confirm(try #require(notice.captureReview.shown))
    #expect(notice.captureReview.shown?.banner == nil && bench.reported.value == [locked])
  }

  @Test func closingThePopoverClosesTheReviewAndTakesTheBannerAway() async throws {
    config.set { $0.reviewCapture = { throw SampleError("the store is locked") } }
    let notice = notice(.site(5))
    notice.captureReview.open()
    await notice.captureReview.confirm(try #require(notice.captureReview.shown))
    notice.popoverClosed()
    #expect(notice.captureReview.shown?.isOpen == false && notice.captureReview.shown?.banner == nil)
    #expect(notice.line == .captureWidened)
  }

  @Test(arguments: [false, true])
  func aReviewThatFailsAfterThePopoverClosedShowsNoBannerAtTheNextOpening(isOpenAgain: Bool) async throws {
    let isHeld = SharedValue(true)
    let locked = SampleError("the store is locked")
    config.set {
      $0.reviewCapture = {
        while isHeld.value { try await Task.sleep(for: .milliseconds(5)) }
        throw locked
      }
    }
    let notice = notice(.site(5))
    let review = notice.captureReview
    review.open()
    let drawn = try #require(review.shown)
    let confirming = Task { await review.confirm(drawn) }
    await until { config.calls == [.reviewCapture(through: 5)] }
    notice.popoverClosed()
    if isOpenAgain {
      notice.popoverOpened()
      review.open()
    }
    isHeld.value = false
    await confirming.value
    #expect(review.shown?.banner == nil && review.shown?.isOpen == isOpenAgain)
    #expect(bench.reported.value == [locked] && !review.isActing)
  }

  @Test func aReviewThatCameToItsEndIsClosedWhenAnotherChangeComes() {
    let notice = notice(.site(5))
    notice.captureReview.open()
    notice.took(.sample())
    notice.took(.sample(captureWidenings: [.windows(7)]))
    #expect(notice.captureReview.shown?.isOpen == false)
  }
}
