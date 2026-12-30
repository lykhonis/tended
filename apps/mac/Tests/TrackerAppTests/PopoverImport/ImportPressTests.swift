import SwiftUI
import Testing
import TrackerCollect
import TrackerCore

@testable import TrackerApp

@MainActor @Suite(.timeLimit(.minutes(1))) struct ImportPressTests {
  private let importer = FakeHistoryImporter()
  private let givesUp = SharedValue(false)
  private let announced = SharedValue<[String]>([])
  private let failed = ImportProgress.sample(.failed(.opencodeFailed, at: 1), done: 3, total: 9)

  private func model(_ importer: (any HistoryImporting)? = nil) -> ImportLineModel {
    ImportLineModel(
      importer: importer ?? self.importer, time: LocalTime(locale: Locale(identifier: "en_GB"), timeZone: .gmt),
      ends: ImportEnds { [announced] text in announced.update { $0.append(text) } },
      untilGivingUp: { [givesUp] in while !givesUp.value { try await Task.sleep(for: .milliseconds(5)) } })
  }

  private func whileOpen(_ model: ImportLineModel, _ steps: () async -> Void) async {
    let following = Task { await model.follow() }
    await until { model.block != nil }
    await steps()
    model.popoverClosed()
    following.cancel()
    await following.value
  }

  private func size(_ model: ImportLineModel) -> CGSize {
    NSHostingController(rootView: ImportBlock(model: model, showRecording: {}).frame(width: Look.Session.width))
      .sizeThatFits(in: CGSize(width: Look.Session.width, height: 1000))
  }

  @Test func whileAStartIsPendingTheButtonIsOffAndKeepsItsSize() async {
    importer.progress = failed
    let model = model()
    await whileOpen(model) {
      let before = size(model)
      #expect(!model.isStarting)
      let press = Task { await model.tryAgain() }
      await until { !importer.calls.isEmpty }
      #expect(model.isStarting && model.block?.action == .tryAgain && size(model) == before)
      givesUp.value = true
      await press.value
      #expect(!model.isStarting)
    }
  }

  @Test func aRefusalShowsTheImportThatRuns() async {
    let model = model(RefusingImporter(before: failed, after: .sample(done: 4, total: 9)))
    await whileOpen(model) {
      await model.tryAgain()
      #expect(model.block?.stage == .reading && model.block?.count == "4 of 9 sessions")
    }
  }

  @Test(arguments: [true, false]) func anEndIsToldOnceWithTheHeadline(isFinished: Bool) async {
    let summary = ImportSummary(
      range: TimeRange(start: 0, end: 1), sessionsStored: 9, observationsStored: 0, skipped: [:])
    let end = isFinished ? ImportProgress.sample(.finished(summary, at: 2), done: 9, total: 9) : failed
    importer.progress = .sample(.listing)
    let model = model()
    await whileOpen(model) {
      importer.progress = .sample(done: 1, total: 9)
      await until { model.block?.stage == .reading }
      #expect(announced.value.isEmpty)
      importer.progress = end
      await until { model.block?.action != nil }
      importer.progress = end
      try? await Task.sleep(for: .milliseconds(30))
      #expect(announced.value == [model.block?.headline])
    }
  }

  @Test func anEndWhileThePopoverWasClosedIsNotTold() async {
    importer.progress = .sample(done: 1, total: 9)
    let model = model()
    await whileOpen(model) {}
    importer.progress = failed
    await whileOpen(model) { await until { model.block?.action == .tryAgain } }
    #expect(announced.value.isEmpty)
  }

  @Test func aRetryThatWaitedWhileThePopoverClosedChangesNothing() async {
    let slow = SlowImporter(failed)
    let model = model(slow)
    await whileOpen(model) {}
    let press = Task { await model.tryAgain() }
    await until { slow.isAsked.value }
    model.popoverClosed()
    slow.present.value = .sample(done: 5, total: 9)
    slow.isHeld.value = false
    await press.value
    #expect(model.progress == failed && !model.isSettled && !model.isStarting)
    #expect(model.block?.isLow == true)
  }
}

private struct SlowImporter: HistoryImporting {
  let present: SharedValue<ImportProgress>
  let isHeld = SharedValue(true)
  let isAsked = SharedValue(false)

  init(_ progress: ImportProgress) { present = SharedValue(progress) }

  var progress: ImportProgress? {
    get async {
      isAsked.value = true
      while isHeld.value { try? await Task.sleep(for: .milliseconds(2)) }
      return present.value
    }
  }

  var updates: AsyncStream<ImportProgress?> { AsyncStream { $0.yield(present.value) } }
  func start(range: TimeRange) async -> Bool { false }
  func stop() async {}
}
