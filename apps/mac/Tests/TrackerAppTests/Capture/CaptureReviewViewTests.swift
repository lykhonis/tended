import AppKit
import SwiftUI
import Testing
import TrackerConfig
import TrackerCore

@testable import TrackerApp

@MainActor @Suite(.serialized, .oneKeyboard) struct CaptureReviewViewTests {
  private let bench = NoticeBench()
  private let left = SharedValue(0)
  private let widened = ConfigOverview.sample(captureWidenings: [.site(5)])
  private var calls: [FakeConfigService.Call] { bench.config.calls }

  private func popover(_ notice: NoticeModel?, sessions: SessionsModel? = nil) -> PopoverBody {
    PopoverBody(
      overview: Overview(indicator: .recording, title: "Recording", problem: nil, ribbon: .resting()),
      sessions: sessions, importLine: nil, configNotice: notice, solve: { _ in }, showRecording: {},
      openTimeline: { [left] in left.value += 1 }, settings: { [left] in left.value += 1 },
      quit: { [left] in left.value += 1 })
  }

  private func height(_ view: some View) -> CGFloat {
    NSHostingController(rootView: view)
      .sizeThatFits(in: CGSize(width: Look.Popover.width, height: 2000)).height
  }

  private func open(
    _ overview: ConfigOverview, hasSessions: Bool = false, stillFor still: Duration = .seconds(600)
  ) async throws -> (NoticeModel, KeyboardWindow) {
    bench.config.overview = overview
    let sessions = hasSessions ? SessionsModel.preview(.firstOfMany(3)) : nil
    await sessions?.refresh()
    let model = bench.model(isPopoverOpen: true, showing: overview)
    let window = KeyboardWindow()
    try await window.open(
      popover(model, sessions: sessions)
        .environment(\.stillAfterAMove, still)
        .whileSeen(opened: model.popoverOpened, closed: model.popoverClosed, everyHalfMinute: {}))
    await settle(window)
    return (model, window)
  }

  private func settle(_ window: KeyboardWindow) async {
    var last: CGSize?
    await until {
      defer { last = window.contentView?.fittingSize }
      return last == window.contentView?.fittingSize
    }
  }

  private func changeOfSize(_ window: KeyboardWindow, after work: () async throws -> Void) async throws {
    let before = window.contentView?.fittingSize
    try await work()
    await until { window.contentView?.fittingSize != before }
    #expect(window.contentView?.fittingSize != before)
    await settle(window)
  }

  private func isButton(_ frame: CGRect) -> Bool { frame.minX > 200 && frame.height < 40 && frame.minY > 60 }
  private func isOpen(_ model: NoticeModel) -> Bool { model.shownCaptureReview?.isOpen == true }

  @Test func theRowStandsBelowWhatWasTakenBackAndAboveTheSessions() async throws {
    let (model, window) = try await open(.noticed(3), hasSessions: true)
    defer { window.close() }
    bench.config.overview = widened
    try await changeOfSize(window) { await model.act(.undoing(3)) }
    #expect(model.takenBack != nil && model.shownCaptureReview != nil)
    var frames: [CGRect] = []
    for _ in 0..<10 {
      if let frame = window.focusedFrame, !frames.contains(frame) { frames.append(frame) }
      await window.tab()
    }
    let button = try #require(frames.first(where: isButton))
    let list = try #require(frames.first { $0.height > 100 && $0.maxY < button.minY })
    let takenBack = try #require(frames.first { $0.minY > button.maxY })
    #expect(list.maxY < button.minY && takenBack.minX < button.minX)
  }

  @Test func theRowAloneKeepsTheSpaceBelowTheState() {
    let model = bench.model(showing: widened)
    let row = height(
      CaptureReviewView(model: model.captureReview, shown: model.shownCaptureReview).frame(width: Look.Session.width))
    #expect(row > Look.Row.gapBelow)
    #expect(height(popover(model)) == height(popover(nil)) + Look.Popover.spacing + row)
  }

  @Test func theOpenListAndTheBannerMakeTheRowHigher() async throws {
    bench.config.set { $0.reviewCapture = { throw SampleError("the store is locked") } }
    let model = bench.model(isPopoverOpen: true, showing: widened)
    let closed = height(popover(model))
    model.captureReview.open()
    let open = height(popover(model))
    await model.captureReview.confirm(try #require(model.shownCaptureReview))
    #expect(closed < open && open < height(popover(model)))
  }

  @Test func aLongListKeepsItsLargestHeight() {
    func height(_ count: Int) -> CGFloat {
      let model = bench.model(showing: .sample(captureWidenings: (1...count).map(CaptureWidening.windows)))
      model.captureReview.open()
      return self.height(popover(model))
    }
    #expect(height(1) < height(2) && height(20) == height(40))
  }

  @Test func theCountMakesTheClosedRowHigher() {
    func height(_ widenings: CaptureWidening...) -> CGFloat {
      self.height(popover(bench.model(showing: .sample(captureWidenings: widenings))))
    }
    #expect(height(.site(5)) < height(.site(5), .windows(7)))
    #expect(height(.site(5), .windows(7)) == height(.site(5), .windows(7), .app(8)))
  }

  private func inkOfEachEntry(_ count: Int) async throws -> [CGFloat] {
    let model = bench.model(showing: .sample(captureWidenings: (1...count).map(CaptureWidening.windows)))
    model.captureReview.open()
    let host = NSHostingView(
      rootView: CaptureReviewView(model: model.captureReview, shown: model.shownCaptureReview).background(.white))
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = host
    window.setContentSize(host.fittingSize)
    for _ in 0..<5 {
      window.layoutIfNeeded()
      window.displayIfNeeded()
      try await Task.sleep(for: .milliseconds(20))
    }
    let map = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: map)
    let scale = CGFloat(map.pixelsHigh) / host.bounds.height
    let entry: CGFloat = 38
    let list = min(CGFloat(count) * entry, NoticeLook.listHeight)
    let top = host.bounds.height - Look.Row.gapBelow - Look.Session.padding - list
    return (0..<min(count, 3)).map { place in
      let words = top + CGFloat(place) * entry + Look.Session.linesPadding
      let rows = Int(words * scale)..<Int((words + 15) * scale)
      return rows.flatMap { y in
        (0..<map.pixelsWide).map { 1 - (map.colorAt(x: $0, y: y)?.brightnessComponent ?? 1) }
      }.max() ?? 0
    }
  }

  @Test func aListThatGoesOnFadesAtItsEndAndAWholeOneDoesNot() async throws {
    let whole = try await inkOfEachEntry(2)
    let first = try #require(whole.first)
    #expect(first > 0.5 && whole.last == first)
    for count in [3, 5] {
      let ink = try await inkOfEachEntry(count)
      #expect(ink.first == first)
      #expect((ink.last ?? first) < first * 0.7, "\(ink)")
    }
  }

  @Test func aDoubleClickOnReviewConfirmsNothing() async throws {
    let (model, window) = try await open(widened)
    defer { window.close() }
    let button = try await window.place(where: isButton)
    let fromTheTop = window.frame.height - button.y
    try await changeOfSize(window) { try await window.click(button) }
    #expect(isOpen(model))
    for down in stride(from: fromTheTop, to: window.frame.height - 60, by: 4) {
      try await window.click(CGPoint(x: button.x, y: window.frame.height - down))
    }
    #expect(calls.isEmpty && isOpen(model))
  }

  @Test func twoQuickPressesOfSpaceOpenTheListAndConfirmNothing() async throws {
    let (model, window) = try await open(widened)
    defer { window.close() }
    _ = try await window.place(where: isButton)
    try await changeOfSize(window) { try await window.type(.space) }
    #expect(isOpen(model))
    for _ in 0..<6 {
      try await window.type(.space)
      await window.tab()
    }
    #expect(calls.isEmpty && !model.captureReview.isActing)
  }

  @Test func returnNeitherOpensNorConfirms() async throws {
    let (model, window) = try await open(widened, stillFor: .milliseconds(1))
    defer { window.close() }
    try await window.type(.enter)
    _ = try await window.place(where: isButton)
    try await window.type(.enter)
    #expect(!isOpen(model))
    try await changeOfSize(window) { model.captureReview.open() }
    try await Task.sleep(for: .milliseconds(50))
    try await window.type(.enter)
    _ = try await window.place(where: isButton)
    try await window.type(.enter)
    #expect(calls.isEmpty && isOpen(model))
  }

  @Test func aClickOnOKAfterThePauseConfirmsOnce() async throws {
    let (model, window) = try await open(widened, stillFor: .milliseconds(1))
    defer { window.close() }
    let review = try await window.place(where: isButton)
    let fromTheTop = window.frame.height - review.y
    try await changeOfSize(window) { try await window.click(review) }
    #expect(isOpen(model) && calls.isEmpty)
    for _ in 0..<100 where calls.isEmpty {
      try await window.click(CGPoint(x: review.x, y: window.frame.height - fromTheTop))
    }
    await until { !calls.isEmpty && !model.captureReview.isActing }
    #expect(calls == [.reviewCapture(through: 5)])
  }

  @Test(arguments: [ConfigOverview.sample(), .noticed(5), .invalid()])
  func theKeyThatConfirmedPressesNothingAfterIt(next: ConfigOverview) async throws {
    let (model, window) = try await open(widened, stillFor: .milliseconds(1))
    defer { window.close() }
    _ = try await window.place(where: isButton)
    try await changeOfSize(window) { try await window.type(.space) }
    for _ in 0..<100 where calls.isEmpty {
      _ = try await window.place(where: isButton)
      try await window.type(.space)
    }
    await until { !model.captureReview.isActing }
    #expect(calls == [.reviewCapture(through: 5)])
    try await changeOfSize(window) { model.took(next) }
    #expect(model.shownCaptureReview == nil)
    for key in [Key.space, .enter, .space] { try await window.type(key) }
    #expect(calls == [.reviewCapture(through: 5)] && left.value == 0 && !model.isActing)
  }
}
