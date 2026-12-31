import Foundation
import SwiftUI
import Testing
import TrackerCore

@testable import TrackerApp

@MainActor @Suite(.serialized, .oneKeyboard, .timeLimit(.minutes(1))) struct ImportDaysTests {
  private let madrid = TimeZone(identifier: "Europe/Madrid") ?? .gmt

  private func moment(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }

  private func names(_ days: ImportDays) -> [LocalDay] {
    [days.range.start, days.range.end - 1].map { ZoneHistory.day(at: $0, in: days.zone) }
  }

  @Test(arguments: [
    ("2026-10-28T07:00:00Z", "2026-10-22", "2026-10-28"), ("2026-10-28T22:30:00Z", "2026-10-22", "2026-10-28"),
    ("2026-10-28T23:30:00Z", "2026-10-23", "2026-10-29"), ("2026-03-30T22:30:00Z", "2026-03-25", "2026-03-31"),
    ("2026-03-31T21:30:00Z", "2026-03-25", "2026-03-31"),
  ])
  func theWeekHasSevenDaysAroundAChangeOfTheClocks(now: String, first: LocalDay, last: LocalDay) throws {
    #expect(names(ImportDays(upTo: try moment(now).milliseconds, in: madrid)) == [first, last])
  }

  @Test(arguments: [
    ("2026-10-28T07:00:00Z", "2026-10-26T23:00:00Z", "2026-10-27", 24),
    ("2026-10-28T07:00:00Z", "2026-10-25T12:00:00Z", "2026-10-25", 25),
    ("2026-03-31T07:00:00Z", "2026-03-29T00:30:00Z", "2026-03-29", 23),
  ])
  func oneDayIsImportedWhole(now: String, chosen: String, day: LocalDay, hours: Int64) throws {
    var days = ImportDays(upTo: try moment(now).milliseconds, in: madrid)
    days.to = try moment(chosen)
    days.from = try moment(chosen).addingTimeInterval(3600)
    #expect(names(days) == [day, day])
    #expect(days.range.end - days.range.start == hours * 3_600_000)
  }

  @Test func theDaysStayInOrderAndEndToday() throws {
    let now = try moment("2026-01-15T12:00:00Z")
    var days = ImportDays(upTo: now.milliseconds, in: madrid)
    days.to = now.addingTimeInterval(5 * 86_400)
    #expect(names(days) == ["2026-01-09", "2026-01-15"])
    days.to = try moment("2026-01-01T12:00:00Z")
    #expect(names(days) == ["2026-01-09", "2026-01-09"])
    days.from = now
    #expect(names(days) == ["2026-01-09", "2026-01-09"])
    days.from = try moment("2025-12-30T12:00:00Z")
    #expect(names(days) == ["2025-12-30", "2026-01-09"])
    #expect(days.possibleFrom.contains(days.to) && days.possibleTo.contains(days.from) && days.possibleTo.contains(now))
    #expect(!days.possibleFrom.contains(now) && !days.possibleTo.contains(now.addingTimeInterval(86_400)))
  }

  @Test func anOpenSheetKeepsItsZone() throws {
    let days = ImportDays(upTo: 0, in: .autoupdatingCurrent)
    #expect(days.zone.identifier == TimeZone.current.identifier && days.zone != .autoupdatingCurrent)
  }

  @Test(arguments: [0, 100, 600]) func aDigitThatWasJustTypedCounts(delay: Int) async throws {
    let bench = MaintenanceBench()
    try await whileSheetIsOpen(bench) { window in
      let from = try #require(window.descendants(NSDatePicker.self).first)
      window.makeFirstResponder(from)
      window.sendEvent(try key("1", 18, in: window))
      try await Task.sleep(for: .milliseconds(delay))
      #expect(window.performKeyEquivalent(with: try key("\r", 36, in: window)))
      await until { !bench.importer.calls.isEmpty }
      #expect(bench.importer.calls == [.start(TimeRange(start: 1_767_225_600_000, end: 1_768_521_600_000))])
    }
  }

  private func datePickers(_ window: KeyWindow) -> [NSDatePicker] {
    window.descendants(NSDatePicker.self).sorted {
      $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX
    }
  }

  private func datePicker(at index: Int, in window: KeyWindow) -> NSDatePicker? {
    datePickers(window).dropFirst(index).first
  }

  private func isEditing(_ window: KeyWindow) -> Bool {
    datePickers(window).contains { $0.currentEditor() != nil }
  }

  private func focus(_ index: Int, in window: KeyWindow) throws {
    let target = datePicker(at: index, in: window)
    try #require(target != nil)
    window.makeFirstResponder(nil)
    window.makeFirstResponder(target)
  }

  private func reached(_ condition: @MainActor () -> Bool) async {
    await until(condition)
    #expect(condition())
  }

  private func type(_ digits: [(String, UInt16)], into picker: Int, of window: KeyWindow) throws {
    try focus(picker, in: window)
    for (digit, code) in digits { window.sendEvent(try key(digit, code, in: window)) }
  }

  private func pressReturn(in window: KeyWindow, at picker: Int) async throws {
    if !isEditing(window) { try focus(picker, in: window) }
    let focused = window.firstResponder
    #expect(window.performKeyEquivalent(with: try key("\r", 36, in: window)))
    await reached { window.firstResponder !== focused }
  }

  private func january(_ first: Int64, _ last: Int64) -> TimeRange {
    TimeRange(start: 1_767_225_600_000 + (first - 1) * 86_400_000, end: 1_767_225_600_000 + last * 86_400_000)
  }

  private nonisolated static let limited: [(picker: Int, digits: [(String, UInt16)], first: Int64, last: Int64)] = [
    (0, [("1", 18), ("4", 21)], 12, 12), (1, [("1", 18)], 9, 9), (1, [("2", 19), ("0", 29)], 9, 15),
    (1, [("\u{F703}", 124), ("\u{F703}", 124), ("2", 19)], 9, 9),
  ]

  @Test(arguments: limited)
  func aDayThatHadToBeLimitedIsShownBeforeItIsImported(
    picker: Int, digits: [(String, UInt16)], first: Int64, last: Int64
  ) async throws {
    let bench = MaintenanceBench()
    try await whileSheetIsOpen(bench) { window in
      bench.history.days?.to = Date(milliseconds: january(12, 12).start + 43_200_000)
      await reached { datePicker(at: 1, in: window)?.dateValue == bench.history.days?.to }
      try type(digits, into: picker, of: window)
      for _ in 0..<2 { try await pressReturn(in: window, at: picker) }
      #expect(bench.importer.calls.isEmpty)
      #expect(bench.history.days?.range == january(first, last))
      bench.seconds.over.value = [1]
      await reached { bench.history.days?.hasUnseenCorrection == false }
      try await pressReturn(in: window, at: picker)
      await reached { !bench.importer.calls.isEmpty }
      #expect(bench.importer.calls == [.start(january(first, last))])
    }
  }

  private let twenty: [(String, UInt16)] = [("2", 19), ("0", 29)]

  @Test func eachCorrectionHasASecondOfItsOwn() async throws {
    let bench = MaintenanceBench()
    try await whileSheetIsOpen(bench) { window in
      try type(twenty, into: 1, of: window)
      await until { bench.seconds.started.value == 1 }
      try type(twenty, into: 0, of: window)
      await reached { bench.history.days?.corrections == 2 }
      bench.seconds.over.value = [1]
      try await pressReturn(in: window, at: 0)
      #expect(bench.importer.calls.isEmpty)
      #expect(bench.history.days?.range == january(15, 15))
      bench.seconds.over.value = [1, 2]
      await reached { bench.history.days?.hasUnseenCorrection == false }
      try await pressReturn(in: window, at: 0)
      await reached { !bench.importer.calls.isEmpty }
      #expect(bench.importer.calls == [.start(january(15, 15))])
    }
  }

  @Test func aPossibleDayTypedOverACorrectionIsImportedAtOnce() async throws {
    let bench = MaintenanceBench()
    try await whileSheetIsOpen(bench) { window in
      try type(twenty, into: 1, of: window)
      await reached { bench.history.days?.corrections == 1 }
      try type([("1", 18), ("2", 19)], into: 1, of: window)
      try await pressReturn(in: window, at: 1)
      await reached { !bench.importer.calls.isEmpty }
      #expect(bench.importer.calls == [.start(january(9, 12))])
    }
  }

  @Test func aPossibleDayInOneFieldLeavesTheCorrectionOfTheOther() async throws {
    let bench = MaintenanceBench()
    try await whileSheetIsOpen(bench) { window in
      try type(twenty, into: 1, of: window)
      await reached { bench.history.days?.corrections == 1 }
      try type([("1", 18), ("2", 19)], into: 0, of: window)
      try await pressReturn(in: window, at: 0)
      #expect(bench.importer.calls.isEmpty)
      #expect(bench.history.days?.range == january(12, 15))
    }
  }

  @Test func theLastPossibleDayIsImportedAtOnce() async throws {
    let bench = MaintenanceBench()
    try await whileSheetIsOpen(bench) { window in
      try type([("1", 18), ("5", 23)], into: 0, of: window)
      try await pressReturn(in: window, at: 0)
      await reached { !bench.importer.calls.isEmpty }
      #expect(bench.importer.calls == [.start(january(15, 15))])
    }
  }

  private func whileSheetIsOpen(_ bench: MaintenanceBench, _ steps: (KeyWindow) async throws -> Void) async throws {
    let following = Task { await bench.history.follow() }
    await until { bench.history.canImport }
    bench.history.askForDays()
    let window = KeyWindow(NSHostingController(rootView: Sheet(model: bench.history)))
    await reached { datePickers(window).count == 2 }
    try await steps(window)
    bench.givesUp.value = true
    following.cancel()
    await following.value
  }

  private func key(_ characters: String, _ code: UInt16, in window: NSWindow) throws -> NSEvent {
    try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
  }
}

private struct Sheet: View {
  let model: HistoryImportModel

  var body: some View {
    if let days = model.days {
      ImportDaysView(model: model, days: days).environment(\.locale, Locale(identifier: "en_GB"))
    }
  }
}
