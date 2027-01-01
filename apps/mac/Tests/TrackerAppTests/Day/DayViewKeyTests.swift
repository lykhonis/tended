import AppKit
import SwiftUI
import Testing
import TrackerCore

@testable import TrackerApp

struct Stroke: Sendable {
  let code: UInt16
  let characters: String
  var flags: NSEvent.ModifierFlags = []

  static let up = Stroke(code: 126, characters: "\u{F700}", flags: [.numericPad, .function])
  static let down = Stroke(code: 125, characters: "\u{F701}", flags: [.numericPad, .function])
  static let left = Stroke(code: 123, characters: "\u{F702}", flags: [.numericPad, .function])
  static let right = Stroke(code: 124, characters: "\u{F703}", flags: [.numericPad, .function])
  static let enter = Stroke(code: 36, characters: "\r")
  static let delete = Stroke(code: 51, characters: "\u{7F}")
  static let deleteForward = Stroke(code: 117, characters: "\u{F728}", flags: .function)
  static let escape = Stroke(code: 53, characters: "\u{1B}")
  static let undo = Stroke(code: 6, characters: "z", flags: .command)

  var shifted: Stroke { Stroke(code: code, characters: characters, flags: flags.union(.shift)) }
}

@MainActor private enum HandledEvent {
  // Only the main thread sends events and asks for them.
  private nonisolated(unsafe) static var event: NSEvent?

  private static let answersForTheApplication: Bool = {
    guard let method = class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.currentEvent))
    else { return false }
    let answer: @convention(block) (NSApplication) -> NSEvent? = { _ in event }
    method_setImplementation(method, imp_implementationWithBlock(answer))
    return true
  }()

  static func during(_ handled: NSEvent, _ work: () -> Void) throws {
    try #require(answersForTheApplication)
    event = handled
    work()
    event = nil
  }
}

extension NSWindow {
  fileprivate func type(_ stroke: Stroke, isHeld: Bool = false) async throws {
    for type in [NSEvent.EventType.keyDown] + (isHeld ? [] : [.keyUp]) {
      let event = try event(type, stroke, isHeld: isHeld)
      try HandledEvent.during(event) { sendEvent(event) }
    }
    await Task {}.value
  }

  // A button takes its key only once it is drawn.
  fileprivate func press(_ stroke: Stroke, isHeld: Bool = false) async throws {
    let event = try event(.keyDown, stroke, isHeld: isHeld)
    var isTaken = false
    await until {
      try? HandledEvent.during(event) { isTaken = performKeyEquivalent(with: event) }
      return isTaken
    }
    try #require(isTaken)
    await Task {}.value
  }

  private func event(_ type: NSEvent.EventType, _ stroke: Stroke, isHeld: Bool) throws -> NSEvent {
    try #require(
      NSEvent.keyEvent(
        with: type, location: .zero, modifierFlags: stroke.flags, timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: windowNumber, context: nil, characters: stroke.characters,
        charactersIgnoringModifiers: stroke.characters, isARepeat: isHeld, keyCode: stroke.code))
  }

  fileprivate var popover: NSWindow? { childWindows?.first { $0.isVisible } }
}

@MainActor @Suite(.serialized, .oneKeyboard) struct DayViewKeyTests {
  private let bench = DayBench()

  private func focusedPopover(of window: NSWindow) async throws -> NSWindow {
    await until { window.popover?.firstResponder is NSView }
    return try #require(window.popover)
  }

  private func open() async throws -> KeyboardWindow {
    let window = KeyboardWindow()
    await bench.show()
    try await window.open(DayView(model: bench.model).frame(width: WindowLook.width, height: WindowLook.height))
    for _ in 0..<12 where bench.model.selection == nil { await window.tab() }
    try #require(bench.model.selection != nil)
    return window
  }

  @Test func arrowsGoThroughTheRowsAndMoveTheRangeAndWithShiftItsEnd() async throws {
    let window = try await open()
    defer { window.close() }
    let rows = try #require(bench.model.content).rows
    #expect(bench.model.selection == DaySelection(row: rows[0], range: nil))
    for stroke in [Stroke.down, .down, .up] { try await window.type(stroke) }
    #expect(bench.model.selection?.row == rows[1])
    let (whole, step) = (InventedDay.wholeMorning, DayModel.step)
    for stroke in [Stroke.right, .right, .left, .right.shifted, .right.shifted, .left.shifted] {
      try await window.type(stroke)
    }
    #expect(bench.model.selection?.range == TimeRange(start: whole.start, end: whole.end + step))
    for _ in 0..<3 { try await window.type(.right, isHeld: true) }
    #expect(bench.model.selection?.range?.start == whole.start + 3 * step)
    try await window.type(.escape)
    #expect(bench.model.selection == nil)
  }

  @Test func returnOpensTheListAndEscapeGivesTheFocusBackToTheTimeline() async throws {
    let window = try await open()
    defer { window.close() }
    let timeline = window.firstResponder
    for stroke in [Stroke.right, .enter] { try await window.type(stroke) }
    let list = try await focusedPopover(of: window)
    #expect(bench.model.choice?.clientID == "client-a")
    try await list.type(.down)
    #expect(bench.model.choice?.clientID == "client-b")
    try await list.type(.escape)
    await until { window.popover == nil && window.firstResponder === timeline }
    #expect(bench.model.choice == nil && bench.model.selection?.range == InventedDay.wholeMorning)
    try await window.type(.right)
    #expect(bench.model.selection?.range?.start == InventedDay.wholeMorning.start + DayModel.step)
    #expect(bench.corrections.calls.value.isEmpty)
  }

  @Test func returnInTheListAssignsTheRangeAndGivesTheFocusBack() async throws {
    let window = try await open()
    defer { window.close() }
    let timeline = window.firstResponder
    for stroke in [Stroke.right, .enter] { try await window.type(stroke) }
    let list = try await focusedPopover(of: window)
    for stroke in [Stroke.down, .enter] { try await list.type(stroke) }
    await until { bench.model.canUndo && window.popover == nil && window.firstResponder === timeline }
    #expect(bench.corrections.stored.value.map(\.clientID) == ["client-b"])
    #expect(bench.corrections.stored.value.first?.startAt == InventedDay.wholeMorning.start)
    let row = bench.model.selection?.row
    try await window.type(.down)
    #expect(bench.model.selection?.row != row)
  }

  @Test(arguments: [Stroke.delete, .deleteForward])
  func deleteExcludesOnceAndCommandZTakesItBack(stroke: Stroke) async throws {
    let window = try await open()
    defer { window.close() }
    try await window.type(.right)
    try await window.type(stroke, isHeld: true)
    #expect(bench.corrections.calls.value.isEmpty)
    try await window.type(stroke)
    await until { bench.model.canUndo }
    #expect(bench.corrections.stored.value.map(\.kind) == [.exclude])
    try await window.press(.undo)
    await until { bench.model.undosNewestFirst.isEmpty }
    #expect(bench.corrections.stored.value.map { $0.revertedAt != nil } == [true])
  }

  @Test func returnThatIsHeldNeitherChoosesNorAssigns() async throws {
    let window = try await open()
    defer { window.close() }
    for stroke in [Stroke.down, .enter] { try await window.type(stroke) }
    let list = try await focusedPopover(of: window)
    for _ in 0..<5 { try await list.type(.enter, isHeld: true) }
    #expect(bench.model.choice?.clientID == "client-a" && bench.model.effect.state == .idle)
    for stroke in [Stroke.down, .enter] { try await list.type(stroke) }
    await until { bench.model.effect.state.effect != nil && window.popover != nil && window.popover !== list }
    let effect = try #require(window.popover)
    for _ in 0..<5 { try await effect.press(.enter, isHeld: true) }
    #expect(bench.corrections.calls.value.isEmpty)
    try await effect.press(.enter)
    await until { bench.model.canUndo }
    #expect(bench.corrections.stored.value.map(\.sessionID) == ["ses-copy"])
    try await effect.press(.undo)
    await until { bench.model.undosNewestFirst.isEmpty }
    #expect(bench.corrections.stored.value.map { $0.revertedAt != nil } == [true])
  }

  @Test func commandZTakesBackTheNewerFirst() async throws {
    let window = try await open()
    defer { window.close() }
    await bench.model.untilAssigned("ses-tools", to: try #require(bench.model.target("client-b")))
    bench.model.putAside(try #require(bench.model.shownPlace))
    bench.model.select(InventedDay.wholeMorning, on: DayRow(owner: .client("client-a")))
    await bench.model.exclude()
    try await window.press(.undo)
    await until { bench.model.undosNewestFirst.count == 1 && bench.model.canUndo }
    #expect(bench.corrections.stored.value.map { $0.revertedAt != nil } == [false, true])
    try await window.press(.undo)
    await until { bench.model.undosNewestFirst.isEmpty }
    #expect(bench.corrections.stored.value.map { $0.revertedAt != nil } == [true, true])
  }
}
