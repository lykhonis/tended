import SwiftUI
import Testing
import TrackerConfig
import TrackerCore

@testable import TrackerApp

@MainActor @Suite(.serialized, .oneKeyboard) struct ConfigLineViewTests {
  private let bench = NoticeBench()
  private let solved = SharedValue(0)
  private let left = SharedValue(0)
  private let drawn = SharedValue(ShownNotice?.none)

  private func popover(
    _ notice: NoticeModel?, problem: Overview.Problem? = nil, sessions: SessionsModel? = nil
  ) -> PopoverBody {
    let overview = Overview(
      indicator: problem == nil ? .recording : .notRecording, title: "Recording", problem: problem,
      ribbon: .resting())
    return PopoverBody(
      overview: overview, sessions: sessions, importLine: nil, configNotice: notice,
      solve: { [solved] _ in solved.value += 1 }, showRecording: {}, openTimeline: { [left] in left.value += 1 },
      settings: { [left] in left.value += 1 },
      quit: { [left] in left.value += 1 })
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
        .background { DrawnNotice(model: model, drawn: drawn) }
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

  private func isButtonOfTheLine(_ frame: CGRect) -> Bool { frame.minX > 200 && frame.minY > 60 }

  private func holdTheRestore() {
    bench.config.set {
      $0.restoreFile = {
        try await Task.sleep(for: .seconds(600))
        return .restored(.version)
      }
    }
  }

  private func holdTheUndo() {
    bench.config.set {
      $0.undo = {
        try await Task.sleep(for: .seconds(600))
        return .undone(.holds(.version))
      }
    }
  }

  private func tabToTheAction(_ model: NoticeModel, _ window: KeyboardWindow, pressing key: Key = .space) async throws {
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
    try await tabToTheAction(model, window, pressing: .enter)
    #expect(!model.isActing)
    try await tabToTheAction(model, window)
    #expect(model.isActing)
  }

  @Test(arguments: [true, false], [true, false])
  func noKeyAtTheOpeningUndoesAChangeAndTabReachesTheUndo(leavesStarter: Bool, hasSessions: Bool) async throws {
    holdTheUndo()
    let (model, window) = try await openWithKeyboard(
      .noticed(undoLeavesStarter: leavesStarter), hasSessions: hasSessions)
    defer { window.close() }
    try await window.type(.enter)
    try await window.type(.space)
    #expect(!model.isActing)
    try await tabToTheAction(model, window, pressing: .enter)
    #expect(!model.isActing)
    try await tabToTheAction(model, window)
    #expect(model.isActing && bench.config.calls == [.undoing(2)])
  }

  private func undoByKeyboard(leaving next: ConfigOverview) async throws -> (NoticeModel, KeyboardWindow) {
    let (model, window) = try await openWithKeyboard(.noticed(3))
    let before = window.contentView?.fittingSize
    bench.config.overview = next
    try await pressTheActionByKeyboard(model, window, calling: .undoing(3))
    #expect(model.takenBack != nil)
    await until { window.contentView?.fittingSize != before }
    #expect(window.contentView?.fittingSize != before)
    return (model, window)
  }

  @Test(arguments: [ConfigOverview.noticed(2), .sample(), .invalid()])
  func theKeyThatUndidAChangePressesNothingAfterIt(next: ConfigOverview) async throws {
    let (model, window) = try await undoByKeyboard(leaving: next)
    defer { window.close() }
    for key in [Key.space, .enter, .space] { try await window.type(key) }
    #expect(bench.config.calls == [.undoing(3)] && !model.isActing && left.value == 0)
  }

  @Test(
    arguments: [UndoResult.fileChanged, .notLatest],
    [ConfigOverview.noticed(2), .noticed(3), .sample(), .invalid()])
  func theKeyOfAnUndoThatWasRefusedPressesNothingAfterIt(result: UndoResult, next: ConfigOverview) async throws {
    bench.config.set { $0.undo = { result } }
    let (model, window) = try await openWithKeyboard(.noticed(2))
    defer { window.close() }
    let before = window.contentView?.fittingSize
    bench.config.overview = next
    try await pressTheActionByKeyboard(model, window, calling: .undoing(2))
    await until { window.contentView?.fittingSize != before }
    #expect(model.banner != nil && model.words?.action == nil && window.contentView?.fittingSize != before)
    for key in [Key.space, .enter, .space] { try await window.type(key) }
    #expect(bench.config.calls == [.undoing(2)] && left.value == 0)
  }

  @Test(arguments: [true, false])
  func theUndoOfTheChangeBeforeIsReachedByTabAloneAtTheNextOpening(isSeenFirst: Bool) async throws {
    let (model, window) = try await undoByKeyboard(leaving: .noticed(2))
    defer { window.close() }
    holdTheUndo()
    let before = window.contentView?.fittingSize
    await window.hide()
    await until { window.contentView?.fittingSize != before }
    #expect(window.contentView?.fittingSize != before)
    window.comeForward(isSeenFirst: isSeenFirst)
    #expect(model.words?.action == .undoing(2))
    for key in [Key.space, .enter] { try await window.type(key) }
    #expect(!model.isActing && bench.config.calls == [.undoing(3)])
    try await tabToTheAction(model, window)
    #expect(model.isActing && bench.config.calls == [.undoing(3), .undoing(2)])
  }

  @Test func theFocusDoesNotPassFromOneUndoToTheNext() async throws {
    bench.config.set { $0.undo = { .fileChanged } }
    let (model, window) = try await openWithKeyboard(.noticed(2))
    defer { window.close() }
    try await pressTheActionByKeyboard(model, window, calling: .undoing(2))
    holdTheUndo()
    let before = window.contentView?.fittingSize
    model.took(.noticed(3, changes: [.rate, ConfigChange(path: "/clients/client-b/rate", before: nil, after: "90")]))
    await until { window.contentView?.fittingSize != before }
    #expect(window.contentView?.fittingSize != before)
    try await window.type(.space)
    #expect(!model.isActing)
    try await reopen(window)
    try await tabToTheAction(model, window)
    #expect(model.isActing)
  }

  private func reopen(_ window: KeyboardWindow) async throws {
    await window.hide()
    window.comeForward()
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
    try await tabToTheAction(model, window)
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
    try await reopen(window)
    try await tabToTheAction(model, window)
    #expect(model.isActing)
  }

  @Test(arguments: [ConfigOverview.invalid(), .invalid(versionInForce: nil), .noticed()], [true, false])
  func aLineThatCameWhileThePopoverWasClosedIsReachedByTabAlone(line: ConfigOverview, isSeenFirst: Bool) async throws {
    holdTheRestore()
    holdTheUndo()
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
    try await tabToTheAction(model, window)
    #expect(model.isActing)
  }

  @Test(arguments: 0..<5) func theFocusAndTheOrderOfTabStayWhenTheWindowIsSeenAgain(tabs: Int) async throws {
    let (_, window) = try await openWithKeyboard(.sample(fileWriteFailed: true), hasSessions: true)
    defer { window.close() }
    for _ in 0..<tabs { await window.tab() }
    let focused = try #require(window.firstResponder)
    let order = await window.orderOfTab()
    #expect(window.firstResponder === focused && Set(order).count == 5)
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

  @Test(arguments: [
    (ConfigOverview?.none, NoticeWords.Action.tryStart, FakeConfigService.Call.start),
    (.sample(lookProblem: .storeFailed), .tryLook, .look),
    (.sample(fileWriteFailed: true), .writeAgain, .restoreFile(replacing: nil)),
    (.invalid(), .restore(.broken), .restoreFile(replacing: .broken)),
    (.invalid(versionInForce: nil), .replaceWithStarter(.broken), .restoreFile(replacing: .broken)),
  ])
  func aSecondClickUndoesNoChange(
    overview: ConfigOverview?, action: NoticeWords.Action, call: FakeConfigService.Call
  ) async throws {
    if overview == nil { await bench.failStart() }
    let earlier = bench.config.calls
    try await expectNoPressAfter(action, call, on: overview ?? .sample(), leaving: .noticed(), earlier: earlier)
  }

  @Test func aSecondClickAfterARefusalDoesNotUndoWhatTheCautionSays() async throws {
    bench.config.set { $0.undo = { .notLatest } }
    try await expectNoPressAfter(
      .undoing(2), .undoing(2), on: .noticed(), leaving: .noticed(versionInForce: 3))
  }

  @Test func aDoubleClickOnTheRestoreOfARealFileUndoesNoChange() async throws {
    try await withTemporaryFolder { folder in
      let file = "\(folder)/home/config/config.yaml"
      func save(_ text: String) throws { try Data(text.utf8).write(to: URL(filePath: file)) }
      func rate(_ rate: Int) -> String {
        "version: 1\nclients:\n  - {id: client-a, name: Client A, currency: EUR, rate: \(rate)}\n"
      }
      let service = try ConfigService.real(in: folder)
      try await service.start()
      for text in [rate(100), rate(110), "version: 1\nclients: ["] {
        try save(text)
        try await service.look()
      }
      let model = NoticeModel(
        config: service, mark: bench.mark, start: bench.start, time: NoticeBench.time, isPopoverOpen: true, showFile: {}
      )
      model.took(await service.overview)
      let window = KeyboardWindow()
      defer { window.close() }
      try await window.open(popover(model))
      let button = try await window.place { isButtonOfTheLine($0) }
      let before = window.contentView?.fittingSize
      try await window.click(button)
      await until { !model.isActing && model.line == .notice }
      await until { window.contentView?.fittingSize != before }
      try await window.click(button)
      await until { !model.isActing }
      #expect(try String(contentsOf: URL(filePath: file), encoding: .utf8) == rate(110))
      #expect(model.takenBack == nil && model.line == .notice)
    }
  }

  private func expectNoPressAfter(
    _ action: NoticeWords.Action, _ call: FakeConfigService.Call, on overview: ConfigOverview,
    leaving next: ConfigOverview, earlier: [FakeConfigService.Call] = []
  ) async throws {
    let (model, window) = try await openWithKeyboard(overview)
    defer { window.close() }
    #expect(model.words?.action == action)
    let button = try await window.place { model.words?.action != nil && isButtonOfTheLine($0) }
    let before = drawn.value
    bench.config.overview = next
    try await window.click(button)
    await until { !model.isActing && bench.config.calls.count > earlier.count }
    #expect(bench.config.calls == earlier + [call])
    model.took(next)
    await until { drawn.value == model.shown }
    #expect(drawn.value == model.shown && drawn.value != before)
    window.layoutIfNeeded()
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

  @Test func whatWasTakenBackShowsWithoutALineAndAboveOne() async {
    let model = bench.model(isPopoverOpen: true, showing: .noticed(3))
    let nothing = height(popover(nil))
    bench.config.overview = .noticed(2)
    await model.act(.undoing(3))
    let alone = height(popover(model))
    #expect(alone > nothing)
    model.took(.sample(fileWriteFailed: true))
    #expect(height(popover(model)) > alone)
  }

  @Test func theCautionOfAnUndoShows() {
    let plain = height(popover(bench.model(showing: .noticed())))
    #expect(height(popover(bench.model(showing: .noticed(undoLeavesStarter: true)))) > plain)
  }

  @Test func whyAnActionIsHeldBackShows() {
    let words = NoticeWords(
      sign: .changed, text: "Configuration changed", heldBack: "Open this again to undo the change.")
    var silent = words
    silent.heldBack = nil
    #expect(
      height(ConfigLineView(shown: ShownNotice(words: words), leads: true) { _ in })
        > height(ConfigLineView(shown: ShownNotice(words: silent), leads: true) { _ in }))
  }

  @Test(arguments: [false, true])
  func theBannerOfARefusalShowsAfterItsLineIsGone(wasSomethingTakenBack: Bool) {
    let banner = Banner(explanation: Explanation(text: "The change was not undone."), isError: true)
    let takenBack = wasSomethingTakenBack ? NoticeWords(sign: .undone, text: "Change undone") : nil
    func line(_ banner: Banner?) -> ConfigLineView {
      ConfigLineView(shown: ShownNotice(words: nil, takenBack: takenBack, banner: banner), leads: true) { _ in }
    }
    #expect(height(line(banner)) > height(line(nil)))
  }

  @Test func aRefusalKeepsThePopoverHigherAfterItsLineIsGone() async {
    bench.config.set { $0.undo = { .notLatest } }
    let model = bench.model(isPopoverOpen: true, showing: .noticed())
    await model.act(.undoing(2))
    model.took(.sample())
    #expect(model.line == nil && height(popover(model)) > height(popover(nil)))
  }

  private enum PlaceOutsideTheLine: CaseIterable { case sessions, settings, quit }

  @Test(arguments: PlaceOutsideTheLine.allCases, [ConfigOverview.noticed(3), .invalid(), .sample()])
  private func anOverviewThatArrivesByItselfLeavesTheFocusWhereItIs(
    place: PlaceOutsideTheLine, next: ConfigOverview
  ) async throws {
    let (model, window) = try await openWithKeyboard(.noticed(2), hasSessions: true)
    defer { window.close() }
    await until { (window.focusedFrame?.height ?? 0) > 100 }
    if place != .sessions {
      _ = try await window.place { $0.maxY < 60 }
      await window.tab()
    }
    if place == .quit { await window.tab() }
    let focused = try #require(window.firstResponder)
    let before = window.contentView?.fittingSize
    model.took(next)
    await until { window.contentView?.fittingSize != before }
    #expect(window.contentView?.fittingSize != before && model.words?.action == nil)
    #expect(window.firstResponder === focused)
    try await window.type(.space)
    #expect(left.value == (place == .sessions ? 0 : 1))
  }

  @Test func aClickThatIsRefusedLeavesTheKeysNothingToPress() async throws {
    bench.config.set { $0.undo = { .notLatest } }
    let (model, window) = try await openWithKeyboard(.noticed(2), hasSessions: true)
    defer { window.close() }
    let button = try await window.place { isButtonOfTheLine($0) }
    _ = try await window.place { $0.maxY < 60 }
    let before = window.contentView?.fittingSize
    try await window.click(button)
    await until { model.banner != nil && window.contentView?.fittingSize != before }
    #expect(bench.config.calls == [.undoing(2)] && window.contentView?.fittingSize != before)
    for key in [Key.space, .enter] { try await window.type(key) }
    #expect(bench.config.calls == [.undoing(2)] && left.value == 0)
  }

  @Test(arguments: [ConfigOverview.noticed(3), .invalid()])
  func anOverviewThatTakesTheActionWithTheFocusLeavesNoOtherToPress(next: ConfigOverview) async throws {
    let (model, window) = try await openWithKeyboard(.noticed(2))
    defer { window.close() }
    _ = try await window.place { isButtonOfTheLine($0) }
    let before = window.contentView?.fittingSize
    model.took(next)
    await until { window.contentView?.fittingSize != before }
    #expect(window.contentView?.fittingSize != before && model.words?.action == nil)
    for key in [Key.space, .enter, .space] { try await window.type(key) }
    #expect(bench.config.calls.isEmpty && left.value == 0)
  }

  @Test func noHeadlineWrapsBesideAnyButton() async throws {
    let actions: [NoticeWords.Action] = [
      .tryStart, .tryLook, .showFile, .writeAgain, .restore(.broken), .replaceWithStarter(.broken), .undoing(2),
    ]
    var shown = [
      ConfigOverview.sample(lookProblem: .storeFailed), .conflict(), .invalid(), .sample(fileWriteFailed: true),
      .noticed(),
    ].map { bench.model(showing: $0).words }
    shown.append(TakenBack(changes: [], versionInForce: 1, holdsStarter: false).words(fileIsCurrent: true))
    await bench.failStart()
    shown.append(bench.model(showing: .sample()).words)
    func height(_ headline: String, _ action: NoticeWords.Action) -> CGFloat {
      let words = NoticeWords(sign: .needsOwner, text: headline, action: action)
      return self.height(ConfigLineView(shown: ShownNotice(words: words), leads: true) { _ in })
    }
    for words in shown {
      let headline = try #require(words).text
      for action in actions { #expect(height(headline, action) == height("A", action), "\(headline)") }
    }
  }

  @Test func theHeadlineStaysWhenTheButtonGoes() {
    let words = NoticeWords(sign: .changed, text: "Configuration changed", action: .undoing(2))
    var held = words
    held.action = nil
    #expect(
      height(ConfigLineView(shown: ShownNotice(words: words), leads: true) { _ in })
        == height(ConfigLineView(shown: ShownNotice(words: held), leads: true) { _ in }))
  }

  @Test func theBannerOfARefusedUndoShows() async {
    let withoutAction = bench.model(isPopoverOpen: true, showing: .noticed(3))
    withoutAction.took(.noticed())
    bench.config.overview = .noticed()
    bench.config.set { $0.undo = { .referenced(["client-a"]) } }
    let refused = bench.model(isPopoverOpen: true, showing: .noticed())
    await refused.act(.undoing(2))
    #expect(refused.words == withoutAction.words && refused.banner != nil)
    #expect(height(popover(refused)) > height(popover(withoutAction)))
  }

  @Test func whatWasTakenBackStandsAboveTheLine() async throws {
    let (_, window) = try await undoByKeyboard(leaving: .sample(fileWriteFailed: true))
    defer { window.close() }
    let words = try #require(window.firstResponder as? NSView)
    await window.tab()
    let button = try #require(window.firstResponder as? NSView)
    func frame(_ view: NSView) -> CGRect { view.convert(view.bounds, to: nil) }
    await until { frame(words).minY > frame(button).maxY }
    #expect(frame(words).minY > frame(button).maxY)
    #expect(isButtonOfTheLine(frame(button)) && !isButtonOfTheLine(frame(words)))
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

private struct DrawnNotice: View {
  let model: NoticeModel
  let drawn: SharedValue<ShownNotice?>

  var body: some View {
    Color.clear.onChange(of: model.shown, initial: true) { drawn.value = $1 }
  }
}
