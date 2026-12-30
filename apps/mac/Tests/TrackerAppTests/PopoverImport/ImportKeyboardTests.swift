import AppKit
import SwiftUI
import Testing
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct ImportKeyboardTests {
  private let importer = FakeHistoryImporter()
  private let line: ImportLineModel
  private let window = FrontWindow()
  private let recordingShown = SharedValue(0)

  init() {
    importer.progress = .sample(.failed(.opencodeFailed, at: 1), done: 3, total: 9)
    importer.startResult.value = false
    line = ImportLineModel(importer: importer)
  }

  private func open(_ sessions: SessionsModel) async {
    await sessions.refresh()
    let following = Task { [line] in await line.follow() }
    await until { line.block != nil }
    following.cancel()
    window.contentViewController = NSHostingController(
      rootView: SessionsView(
        model: sessions, importLine: line, showRecording: { [recordingShown] in recordingShown.value += 1 }))
    window.layoutIfNeeded()
    NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
    try? await Task.sleep(for: .milliseconds(200))
  }

  private func press(_ key: Key) async throws {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      let event = try #require(
        NSEvent.keyEvent(
          with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
          context: nil, characters: key.characters, charactersIgnoringModifiers: key.characters, isARepeat: false,
          keyCode: key.rawValue))
      window.sendEvent(event)
    }
    try await Task.sleep(for: .milliseconds(50))
  }

  @Test func atTheOpeningTheKeysAreThoseOfTheList() async throws {
    let sessions = SessionsModel.preview(.many)
    await open(sessions)
    try await press(.space)
    #expect(importer.calls.isEmpty)
    try await press(.down)
    #expect(sessions.marked == sessions.list?.rows.first?.id && sessions.marked != nil)
  }

  @Test func withoutSessionsAKeyAtTheOpeningStartsNothing() async throws {
    await open(.preview(.none))
    try await press(.space)
    #expect(importer.calls.isEmpty)
  }

  private func focusTheButton() async throws {
    if window.firstResponder === window { window.makeFirstResponder(window.contentView) }
    window.selectNextKeyView(nil)
    try await Task.sleep(for: .milliseconds(100))
  }

  @Test func showOpensTheRecordingAndTakesTheResultAway() async throws {
    let summary = ImportSummary(
      range: TimeRange(start: 0, end: 1), sessionsStored: 2, observationsStored: 0, skipped: [:])
    importer.progress = .sample(.finished(summary, at: 1), done: 2, total: 2)
    await open(.preview(.none))
    try await focusTheButton()
    #expect(recordingShown.value == 0)
    try await press(.space)
    #expect(recordingShown.value == 1)
    #expect(line.block == nil && importer.calls.isEmpty)
  }

  @Test(arguments: [true, false], [Key.space, .enter])
  fileprivate func theButtonIsAStopOfTheKeyboard(hasSessions: Bool, key: Key) async throws {
    await open(.preview(hasSessions ? .many : .none))
    try await focusTheButton()
    try await press(key)
    await until { !importer.calls.isEmpty }
    #expect(importer.calls.count == 1)
  }
}

private enum Key: UInt16 {
  case enter = 36
  case space = 49
  case down = 125

  var characters: String {
    switch self {
    case .enter: "\r"
    case .space: " "
    case .down: "\u{F701}"
    }
  }
}

private final class FrontWindow: NSWindow {
  override var isKeyWindow: Bool { true }

  init() {
    super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    isReleasedWhenClosed = false
  }
}
