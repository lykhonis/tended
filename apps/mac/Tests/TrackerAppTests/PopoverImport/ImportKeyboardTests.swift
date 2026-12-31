import AppKit
import SwiftUI
import Testing
import TrackerCore

@testable import TrackerApp

@MainActor @Suite(.serialized, .oneKeyboard) struct ImportKeyboardTests {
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
    await window.show(
      SessionsView(
        model: sessions, importLine: line, showRecording: { [recordingShown] in recordingShown.value += 1 }))
  }

  @Test func atTheOpeningTheKeysAreThoseOfTheList() async throws {
    let sessions = SessionsModel.preview(.many)
    await open(sessions)
    try await window.press(.space)
    #expect(importer.calls.isEmpty)
    try await window.press(.down)
    #expect(sessions.marked == sessions.list?.rows.first?.id && sessions.marked != nil)
  }

  @Test func withoutSessionsAKeyAtTheOpeningStartsNothing() async throws {
    await open(.preview(.none))
    try await window.press(.space)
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
    try await window.press(.space)
    #expect(recordingShown.value == 1)
    #expect(line.block == nil && importer.calls.isEmpty)
  }

  @Test(arguments: [true, false], [Key.space, .enter])
  func theButtonIsAStopOfTheKeyboard(hasSessions: Bool, key: Key) async throws {
    await open(.preview(hasSessions ? .many : .none))
    try await focusTheButton()
    try await window.press(key)
    await until { !importer.calls.isEmpty }
    #expect(importer.calls.count == 1)
  }
}
