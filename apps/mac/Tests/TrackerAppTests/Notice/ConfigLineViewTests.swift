import SwiftUI
import Testing
import TrackerConfig
import TrackerCore

@testable import TrackerApp

@MainActor @Suite(.serialized, .oneKeyboard) struct ConfigLineViewTests {
  private let bench = NoticeBench()
  private let solved = SharedValue(0)

  private func popover(
    _ notice: NoticeModel?, problem: Overview.Problem? = nil, sessions: SessionsModel? = nil
  ) -> PopoverBody {
    let overview = Overview(
      indicator: problem == nil ? .recording : .notRecording, title: "Recording", problem: problem,
      ribbon: .resting())
    return PopoverBody(
      overview: overview, sessions: sessions, importLine: nil, configNotice: notice,
      solve: { [solved] _ in solved.value += 1 }, showRecording: {}, settings: {}, quit: {})
  }

  private func height(_ view: some View) -> CGFloat {
    NSHostingController(rootView: view.frame(width: Look.Popover.width))
      .sizeThatFits(in: CGSize(width: Look.Popover.width, height: 2000)).height
  }

  private func notice(_ changes: [ConfigChange]) -> PopoverBody {
    popover(bench.model(showing: .noticed(changes: changes)))
  }

  private func shortChanges(_ count: Int) -> [ConfigChange] {
    (0..<count).map { ConfigChange(path: "/clients/client-\($0)/rate", before: "100", after: "110") }
  }

  private func height(ofANoticeWith changes: Int) -> CGFloat { height(notice(shortChanges(changes))) }

  private func openWithKeyboard(
    _ overview: ConfigOverview, hasSessions: Bool = false, problem: Overview.Problem? = nil
  ) async throws -> (NoticeModel, KeyboardWindow) {
    bench.config.overview = overview
    let sessions = SessionsModel.preview(hasSessions ? .many : .none)
    await sessions.refresh()
    let model = bench.model(isPopoverOpen: true, showing: overview)
    let window = KeyboardWindow()
    try await window.open(
      popover(model, problem: problem, sessions: sessions)
        .whileSeen(opened: model.popoverOpened, closed: model.popoverClosed, everyHalfMinute: {}))
    return (model, window)
  }

  @Test func returnPressesTheActionOfTheLine() async throws {
    let (_, window) = try await openWithKeyboard(.sample(lookProblem: .storeFailed))
    defer { window.close() }
    try await window.type(.enter)
    await until { !bench.config.calls.isEmpty }
    #expect(bench.config.calls == [.look] && solved.value == 0)
  }

  @Test(arguments: [nil, "Not here."])
  func whileRecordingHasAnActionReturnPressesNoOther(refusal: String?) async throws {
    let problem = Overview.Problem(text: "The plugin is not installed", action: .change(.install), refusal: refusal)
    let (model, window) = try await openWithKeyboard(.sample(lookProblem: .storeFailed), problem: problem)
    defer { window.close() }
    bench.config.set { $0.look = { try await Task.sleep(for: .seconds(600)) } }
    try await window.type(.enter)
    #expect(solved.value == (refusal == nil ? 1 : 0) && !model.isActing)
  }

  private func holdTheRestore() {
    bench.config.set {
      $0.restoreFile = {
        try await Task.sleep(for: .seconds(600))
        return .restored(.version)
      }
    }
  }

  private func tabToTheRestore(_ model: NoticeModel, _ window: KeyboardWindow, pressing key: Key = .space) async throws
  {
    for _ in 0..<6 where !model.isActing {
      await window.tab()
      try await window.type(key)
    }
  }

  @Test func spacePressesTheButtonThatHasTheFocusAtTheOpening() async throws {
    holdTheRestore()
    let (model, window) = try await openWithKeyboard(.sample(fileWriteFailed: true))
    defer { window.close() }
    try await window.type(.space)
    #expect(model.isActing)
  }

  @Test(arguments: [Int?.some(1), nil], [true, false])
  func noKeyAtTheOpeningRestoresAFileAndTabReachesTheRestore(versionInForce: Int?, hasSessions: Bool) async throws {
    holdTheRestore()
    let (model, window) = try await openWithKeyboard(
      .invalid(versionInForce: versionInForce), hasSessions: hasSessions)
    defer { window.close() }
    try await window.type(.enter)
    try await window.type(.space)
    #expect(!model.isActing)
    try await tabToTheRestore(model, window, pressing: .enter)
    #expect(!model.isActing)
    try await tabToTheRestore(model, window)
    #expect(model.isActing)
  }

  private func pressTheActionByKeyboard(
    _ model: NoticeModel, _ window: KeyboardWindow, calling call: FakeConfigService.Call
  ) async throws {
    for _ in 0..<6 where bench.config.calls.isEmpty {
      await window.tab()
      try await window.type(.space)
      await until { !model.isActing }
    }
    #expect(bench.config.calls == [call])
  }

  @Test func aRestoreThatHadTheFocusHasItNoMoreAtTheNextOpening() async throws {
    let (model, window) = try await openWithKeyboard(.invalid())
    defer { window.close() }
    try await pressTheActionByKeyboard(model, window, calling: .restoreFile(replacing: .broken))
    holdTheRestore()
    await window.hide()
    window.comeForward()
    try await window.type(.space)
    #expect(!model.isActing)
    try await tabToTheRestore(model, window)
    #expect(model.isActing)
  }

  @Test(arguments: [true, false])
  func theFocusDoesNotStayWhenAnActionBecomesARestore(recordingHasAnAction: Bool) async throws {
    let problem = Overview.Problem(text: "The records could not be opened", action: .details)
    let (model, window) = try await openWithKeyboard(
      .sample(fileWriteFailed: true), problem: recordingHasAnAction ? problem : nil)
    defer { window.close() }
    try await pressTheActionByKeyboard(model, window, calling: .restoreFile(replacing: nil))
    holdTheRestore()
    let before = window.contentView?.fittingSize
    model.took(.invalid())
    await until { window.contentView?.fittingSize != before }
    #expect(window.contentView?.fittingSize != before)
    try await window.type(.space)
    #expect(!model.isActing)
    window.goAway()
    window.comeForward()
    try await tabToTheRestore(model, window)
    #expect(model.isActing)
  }

  @Test(arguments: [ConfigOverview.invalid(), .invalid(versionInForce: nil)], [true, false])
  func aLineThatCameWhileThePopoverWasClosedIsReachedByTabAlone(line: ConfigOverview, isSeenFirst: Bool) async throws {
    holdTheRestore()
    let (model, window) = try await openWithKeyboard(.sample())
    defer { window.close() }
    let before = window.contentView?.fittingSize
    window.goAway()
    model.took(line)
    await until { window.contentView?.fittingSize != before }
    #expect(window.contentView?.fittingSize != before)
    window.comeForward(isSeenFirst: isSeenFirst)
    for key in [Key.space, .enter] { try await window.type(key) }
    #expect(!model.isActing)
    try await tabToTheRestore(model, window)
    #expect(model.isActing)
  }

  @Test(arguments: 0..<5) func theFocusAndTheOrderOfTabStayWhenTheWindowIsSeenAgain(tabs: Int) async throws {
    let (_, window) = try await openWithKeyboard(.sample(fileWriteFailed: true), hasSessions: true)
    defer { window.close() }
    for _ in 0..<tabs { await window.tab() }
    let focused = try #require(window.firstResponder)
    let order = await window.orderOfTab()
    #expect(window.firstResponder === focused && Set(order).count == 4)
    NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
    #expect(window.firstResponder === focused)
    #expect(await window.orderOfTab() == order && window.firstResponder === focused)
  }

  @Test(arguments: [
    (ConfigOverview?.none, NoticeWords.Action.tryStart, FakeConfigService.Call.start),
    (.sample(lookProblem: .storeFailed), .tryLook, .look),
    (.sample(fileWriteFailed: true), .writeAgain, .restoreFile(replacing: nil)),
    (.invalid(file: .older), .restore(.older), .restoreFile(replacing: .older)),
  ])
  func aSecondClickRestoresNoFileThatCameAfterTheFirst(
    overview: ConfigOverview?, action: NoticeWords.Action, call: FakeConfigService.Call
  ) async throws {
    if overview == nil { await bench.failStart() }
    let earlier = bench.config.calls
    try await expectNoPressAfter(action, call, on: overview ?? .sample(), leaving: .invalid(), earlier: earlier)
  }

  private func expectNoPressAfter(
    _ action: NoticeWords.Action, _ call: FakeConfigService.Call, on overview: ConfigOverview,
    leaving next: ConfigOverview, earlier: [FakeConfigService.Call] = []
  ) async throws {
    let (model, window) = try await openWithKeyboard(overview)
    defer { window.close() }
    #expect(model.words?.action == action)
    let button = try await window.place { model.words?.action != nil && $0.width > 200 && $0.height < 40 }
    let before = window.contentView?.fittingSize
    bench.config.overview = next
    try await window.click(button)
    await until { !model.isActing && bench.config.calls.count > earlier.count }
    #expect(bench.config.calls == earlier + [call])
    model.took(next)
    await until { window.contentView?.fittingSize != before }
    #expect(window.contentView?.fittingSize != before)
    let top = window.frame.height
    for down in stride(from: top - button.y, to: top - 60, by: 4) {
      try await window.click(CGPoint(x: button.x, y: top - down))
    }
    #expect(bench.config.calls == earlier + [call] && !model.isActing)
  }

  @Test func withoutWordsThePopoverIsAsHighAsBefore() {
    let before = height(popover(nil))
    #expect(before > 0 && height(popover(bench.model())) == before)
    #expect(height(popover(bench.model(showing: .sample()))) == before)
    #expect(height(popover(bench.model(showing: .invalid()))) > before)
  }

  @Test func theListOfChangesGrowsToItsLargestHeight() {
    let one = height(ofANoticeWith: 1)
    let two = height(ofANoticeWith: 2)
    let ten = height(ofANoticeWith: 10)
    #expect(one < two && two < ten)
    #expect(ten == height(ofANoticeWith: 30))
    #expect(ten - height(ofANoticeWith: 0) <= NoticeLook.listHeight + Look.Popover.spacing)
  }

  @Test(arguments: 0...2) func anEntryThatWrapsHasItsWholeHeightInEachPlace(place: Int) {
    let folder = "/work/" + String(repeating: "folder-", count: 8)
    let wrapping = ConfigChange(path: "/ignoredFolders/x", before: nil, after: folder)
    let ownHeight = height(notice([wrapping])) - height(notice([]))
    let shortHeight = height(ofANoticeWith: 1) - height(notice([]))
    #expect(ownHeight > shortHeight)
    var changes = shortChanges(2)
    changes.insert(wrapping, at: place)
    #expect(height(notice(changes)) == height(ofANoticeWith: 3) + ownHeight - shortHeight)
  }

  @Test func theEntriesThatFillTheListAreTheFewestThatDo() {
    let filling = NoticeLook.entriesThatFillTheList
    let row = height(ofANoticeWith: 2) - height(ofANoticeWith: 1)
    let last = height(ofANoticeWith: filling - 1)
    let largest = height(ofANoticeWith: 30)
    #expect(last < largest && last + row >= largest)
    #expect(height(ofANoticeWith: filling) == largest)
  }

  private func layers(ofANoticeWith changes: Int) -> Int {
    let host = NSHostingView(rootView: notice(shortChanges(changes)))
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.contentView = host
    window.setContentSize(host.fittingSize)
    window.layoutIfNeeded()
    window.displayIfNeeded()
    func count(_ layer: CALayer) -> Int { 1 + (layer.sublayers ?? []).map(count).reduce(0, +) }
    return host.layer.map(count) ?? 0
  }

  @Test func aLongListMakesOnlyTheRowsThatShow() {
    let few = layers(ofANoticeWith: 10)
    let many = layers(ofANoticeWith: 1000)
    #expect(few > 0 && many == few)
  }
}
