import AppKit
import SwiftUI
import Testing
import TrackerCollect
import TrackerConfig

@testable import TrackerApp

@MainActor @Suite(.serialized, .oneKeyboard) struct ConfigLinePlaceTests {
  enum Below: CaseIterable { case sessions, failedImport, both, onlyTheFooter }

  @MainActor private struct Popover {
    let model: NoticeModel
    let sessions: SessionsModel?
    let importer: FakeHistoryImporter
    let window: KeyboardWindow
    let left: SharedValue<Int>
    let height: CGFloat

    var button: (CGRect) -> Bool { { $0.minX > 200 && $0.height < 40 && $0.minY > 60 } }
    var hasFocusOnTheList: Bool { (window.focusedFrame?.height ?? 0) > 100 }
    var pressedBelow: Bool {
      !importer.calls.isEmpty || sessions?.list?.open.isEmpty == false || sessions?.marked != nil || left.value > 0
    }

    /// The popover grows and shrinks at its lower edge, so a place on the screen stays at its distance from the top.
    func clickFrom(_ place: CGPoint) async throws {
      let fromTheTop = height - place.y
      let now = window.frame.height
      for down in stride(from: fromTheTop, to: now, by: 8) {
        try await window.click(CGPoint(x: place.x, y: now - down))
      }
    }
  }

  private let bench = NoticeBench()

  private func open(_ overview: ConfigOverview, above below: Below, stillFor still: Duration = .seconds(600))
    async throws -> Popover
  {
    bench.config.overview = overview
    let model = bench.model(isPopoverOpen: true, showing: overview)
    let sessions: SessionsModel? =
      switch below {
      case .sessions, .both: .preview(.firstOfMany(3))
      case .failedImport: .preview(.none)
      case .onlyTheFooter: nil
      }
    await sessions?.refresh()
    let importer = FakeHistoryImporter()
    if below == .failedImport || below == .both {
      importer.progress = .sample(.failed(.opencodeFailed, at: 1), done: 3, total: 9)
    }
    let importLine = ImportLineModel(importer: importer)
    let left = SharedValue(0)
    let window = KeyboardWindow()
    try await window.open(
      PopoverBody(
        overview: Overview(indicator: .recording, title: "Recording", problem: nil, ribbon: .resting()),
        sessions: sessions, importLine: importLine, configNotice: model, solve: { _ in }, showRecording: {},
        openTimeline: { left.value += 1 }, settings: { left.value += 1 }, quit: { left.value += 1 }
      )
      .environment(\.stillAfterAMove, still)
      .whileSeen(opened: model.popoverOpened, closed: model.popoverClosed, everyHalfMinute: {}))
    if importer.progress != nil { await until { importLine.block != nil } }
    await settle(window)
    return Popover(
      model: model, sessions: sessions, importer: importer, window: window, left: left, height: window.frame.height)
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
  }

  @Test func theLineStandsAboveTheImportAndTheSessions() async throws {
    let popover = try await open(.invalid(), above: .both)
    defer { popover.window.close() }
    await until { popover.hasFocusOnTheList }
    _ = await popover.window.orderOfTab()
    var frames: [CGRect] = []
    for _ in 0..<8 {
      if let frame = popover.window.focusedFrame, !frames.contains(frame) { frames.append(frame) }
      await popover.window.tab()
    }
    let buttons = frames.filter(popover.button).sorted { $0.minY > $1.minY }
    let list = try #require(frames.first { $0.height > 100 })
    #expect(buttons.count == 2)
    let (line, importing) = (try #require(buttons.first), try #require(buttons.last))
    #expect(line.minY > importing.maxY && importing.minY > list.maxY)
    #expect(line.maxX == importing.maxX)
  }

  @Test(arguments: Below.allCases) func aSecondClickPressesNothingThatMovedUp(below: Below) async throws {
    let popover = try await open(.invalid(), above: below)
    defer { popover.window.close() }
    let button = try await popover.window.place(where: popover.button)
    bench.config.overview = .sample()
    try await changeOfSize(popover.window) {
      try await popover.window.click(button)
      await until { popover.model.shown == nil }
    }
    #expect(bench.config.calls == [.restoreFile(replacing: .broken)])
    await settle(popover.window)
    try await popover.clickFrom(button)
    #expect(!popover.pressedBelow && bench.config.calls.count == 1)
  }

  @Test(arguments: [Below.sessions, .failedImport]) func aClickForWhatStoodBelowDoesNotPressALineThatCame(
    below: Below
  ) async throws {
    let popover = try await open(.sample(), above: below)
    defer { popover.window.close() }
    try await changeOfSize(popover.window) { popover.model.took(.invalid()) }
    await settle(popover.window)
    let button = try await popover.window.place { popover.button($0) && $0.minY > 200 }
    try await popover.window.click(button)
    await settle(popover.window)
    #expect(bench.config.calls.isEmpty && !popover.model.isActing)
  }

  @Test func afterAWhileClicksCountAgain() async throws {
    let popover = try await open(.invalid(), above: .failedImport, stillFor: .milliseconds(1))
    defer { popover.window.close() }
    popover.model.took(.sample())
    await until { popover.model.shown == nil }
    await settle(popover.window)
    let button = try await popover.window.place(where: popover.button)
    for _ in 0..<100 where popover.importer.calls.isEmpty { try await popover.window.click(button) }
    await until { !popover.importer.calls.isEmpty }
    #expect(!popover.importer.calls.isEmpty)
  }

  @Test(arguments: Below.allCases, [NoticeWords.Action.restore(.broken), .tryLook])
  func theKeyOfAnActionWhoseLineIsGonePressesNothingBelow(below: Below, action: NoticeWords.Action) async throws {
    let popover = try await open(
      action == .tryLook ? .sample(lookProblem: .storeFailed) : .invalid(), above: below)
    defer { popover.window.close() }
    _ = try await popover.window.place(where: popover.button)
    #expect(popover.model.words?.action == action)
    bench.config.overview = .sample()
    try await changeOfSize(popover.window) {
      try await popover.window.type(.space)
      popover.model.took(.sample())
      await until { popover.model.shown == nil }
    }
    await settle(popover.window)
    for key in [Key.space, .enter, .space] { try await popover.window.type(key) }
    #expect(bench.config.calls.count == 1 && !popover.pressedBelow)
  }

  @Test(arguments: [true, false]) func aWindowThatIsKeyAgainLeavesTheFocusWhereItIs(isOnTheLine: Bool) async throws {
    let popover = try await open(.invalid(), above: .both)
    defer { popover.window.close() }
    await until { popover.hasFocusOnTheList }
    _ = try await popover.window.place { isOnTheLine ? popover.button($0) && $0.minY > 300 : $0.maxY < 60 }
    let focused = popover.window.firstResponder
    for _ in 0..<2 {
      popover.window.resignKey()
      popover.window.becomeKey()
      await settle(popover.window)
      for _ in 0..<20 { await Task {}.value }
      #expect(popover.window.firstResponder === focused && !popover.hasFocusOnTheList)
    }
  }

  @Test(arguments: [(0.2, 200), (0.5, 500), (5, 500)])
  func clicksPauseForTheDoubleClickButNeverLong(interval: TimeInterval, milliseconds: Int) {
    #expect(Duration.clickPause(doubleClickInterval: interval) == .milliseconds(milliseconds))
  }

  @Test(arguments: [ConfigOverview.noticed(), .invalid(), .sample(fileWriteFailed: true)], [Below.sessions, .both])
  func atEachOpeningTheKeysAreThoseOfTheListBelowTheLine(overview: ConfigOverview, below: Below) async throws {
    let popover = try await open(overview, above: below)
    defer { popover.window.close() }
    for _ in 0..<2 {
      await until { popover.hasFocusOnTheList }
      #expect(popover.sessions?.marked == nil)
      try await popover.window.type(.down)
      #expect(popover.sessions?.marked != nil && popover.sessions?.marked == popover.sessions?.list?.rows.first?.id)
      popover.window.goAway()
      await until { popover.sessions?.marked == nil }
      popover.window.comeForward()
      await settle(popover.window)
    }
    #expect(bench.config.calls.isEmpty)
  }
}
