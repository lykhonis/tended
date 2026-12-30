import Foundation
import Testing
import TrackerCollect
import TrackerCore

@testable import TrackerApp

@MainActor @Suite(.timeLimit(.minutes(1))) struct ImportTests {
  private nonisolated static let day: Int64 = 86_400_000
  private nonisolated static let newYear2026: Int64 = 1_767_225_600_000
  private nonisolated static let range = TimeRange(start: newYear2026, end: newYear2026 + 9 * day)

  private func moment(_ milliseconds: Int64) -> Date { Date(timeIntervalSince1970: Double(milliseconds) / 1000) }

  private func finished(
    stored: Int = 2, skipped: [ImportSkipReason: Int] = [.commandFailed: 0, .unexpectedOutput: 0],
    range: TimeRange = range
  ) -> ImportProgress {
    .sample(
      .finished(
        ImportSummary(range: range, sessionsStored: stored, observationsStored: 9, skipped: skipped),
        at: MaintenanceBench.lateOn15January2026))
  }

  @Test func theWeekUpToTodayIsProposed() async {
    let bench = MaintenanceBench()
    await bench.whileSeen {
      bench.history.askForDays()
      let today = MaintenanceBench.lateOn15January2026 - MaintenanceBench.lateOn15January2026 % Self.day
      #expect(bench.history.days?.range == TimeRange(start: today - 6 * Self.day, end: today + Self.day))
      #expect(bench.importer.calls.isEmpty)
    }
  }

  @Test func confirmingStartsOneImportOfExactlyTheWholeDaysThatWereChosen() async {
    let bench = MaintenanceBench()
    await bench.whileSeen {
      await bench.history.confirmDays()
      #expect(bench.importer.calls.isEmpty)
      bench.history.askForDays()
      bench.history.days?.from = moment(Self.range.start + 5 * 3_600_000)
      bench.history.days?.to = moment(Self.range.end - 3_600_000)
      let presses = (0..<2).map { _ in Task { await bench.history.confirmDays() } }
      await until { !bench.importer.calls.isEmpty }
      try? await Task.sleep(for: .milliseconds(30))
      #expect(bench.importer.calls == [.start(Self.range)])
      #expect(bench.history.days == nil && !bench.history.canImport)
      bench.history.askForDays()
      #expect(bench.history.days == nil)
      for press in presses { press.cancel() }
    }
  }

  @Test func cancellingStartsNothing() async {
    let bench = MaintenanceBench()
    await bench.whileSeen {
      bench.history.askForDays()
      bench.history.cancelDays()
      await bench.history.confirmDays()
      #expect(bench.importer.calls.isEmpty && bench.history.canImport)
    }
  }

  @Test func theDaysThatAreConfirmedAreThoseOfTheZoneOfTheSheet() async throws {
    let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let bench = MaintenanceBench()
    await bench.whileSeen {
      let shown = ImportDays(upTo: MaintenanceBench.lateOn15January2026, in: tokyo)
      bench.history.days = shown
      let confirmed = Task { await bench.history.confirmDays() }
      await until { !bench.importer.calls.isEmpty }
      #expect(bench.importer.calls == [.start(shown.range)])
      #expect(shown.range.end == 1_768_575_600_000)
      confirmed.cancel()
    }
  }

  @Test func anImportThatRunsShowsAtOnceAndNoOtherCanBeStarted() async {
    let bench = MaintenanceBench()
    bench.importer.progress = .sample(done: 312, total: 1240, secondsLeft: 180)
    await bench.whileSeen {
      let running = bench.history.running
      #expect(running?.label == "312 of 1,240 sessions" && running?.timeLeft == "About 3 min left")
      #expect(running?.done == 312 && running?.total == 1240)
      #expect(!bench.history.canImport)
      bench.history.askForDays()
      #expect(bench.history.days == nil)

      bench.importer.progress = .sample(done: 313, total: 1240, secondsLeft: 120)
      await until { bench.history.running?.done == 313 }
      #expect(bench.history.running?.timeLeft == "About 2 min left")
    }
    #expect(bench.importer.calls.isEmpty)
  }

  @Test func withoutATotalTheSessionsAreBeingListed() async {
    let bench = MaintenanceBench()
    bench.importer.progress = .sample(.listing)
    await bench.whileSeen {
      #expect(bench.history.running == RunningImport(label: "Listing sessions", timeLeft: nil, done: 0, total: nil))
    }
  }

  @Test func anImportStartedElsewhereWhileTheDaysAreChosenIsTheOneThatShows() async {
    let bench = MaintenanceBench()
    await bench.whileSeen {
      bench.history.askForDays()
      bench.importer.progress = .sample(done: 1, total: 5)
      await until { bench.history.running != nil }
      await bench.history.confirmDays()
      #expect(bench.importer.calls.isEmpty && bench.history.days == nil)
      #expect(bench.history.running?.done == 1)
    }
  }

  @Test func aRefusedStartShowsTheImportThatRuns() async {
    let bench = MaintenanceBench()
    bench.importer.startResult.value = false
    await bench.whileSeen {
      bench.history.askForDays()
      await bench.history.confirmDays()
      #expect(bench.importer.calls.count == 1 && bench.history.canImport)
    }
    bench.history.askForDays()
    bench.importer.progress = .sample(done: 4, total: 5)
    await bench.history.confirmDays()
    #expect(bench.history.running?.done == 4)
  }

  @Test func aRetryThatIsRefusedShowsTheImportThatRuns() async {
    let bench = MaintenanceBench()
    let failed = await leaveAFailure(bench)
    let refusing = RefusingImporter(before: failed, after: .sample(done: 4, total: 5))
    let other = MaintenanceBench(importer: refusing)
    let following = Task { await other.history.follow() }
    await until { other.history.failure != nil }
    await other.history.tryAgain()
    #expect(other.history.running?.done == 4 && other.history.failure == nil)
    following.cancel()
    await following.value
  }

  @Test(arguments: [true, false]) func anEndIsToldOnceWhileThePaneIsSeen(isFinished: Bool) async {
    let bench = MaintenanceBench()
    let end = isFinished ? finished() : .sample(.failed(.storeFailed, at: 5))
    bench.importer.progress = .sample(done: 1, total: 5)
    await bench.whileSeen {
      bench.importer.progress = .sample(done: 2, total: 5)
      await until { bench.history.running?.done == 2 }
      #expect(bench.announced.value.isEmpty)
      bench.importer.progress = end
      await until { bench.history.running == nil }
      bench.importer.progress = end
      try? await Task.sleep(for: .milliseconds(30))
      #expect(bench.announced.value == [isFinished ? "2 sessions imported" : "The import did not finish"])
    }
    await bench.whileSeen {}
    #expect(bench.announced.value.count == 1)
  }

  @Test func anEndWhileThePaneWasLeftIsNotTold() async {
    let bench = MaintenanceBench()
    bench.importer.progress = .sample(done: 1, total: 5)
    await bench.whileSeen {}
    bench.importer.progress = finished()
    await bench.whileSeen { await until { bench.history.running == nil } }
    #expect(bench.announced.value.isEmpty)
  }

  @Test(arguments: [true, false]) func aPressShowsTheListingAtOnceAndGoesBackWithoutAnImport(isRefused: Bool) async {
    let bench = MaintenanceBench()
    bench.importer.startResult.value = !isRefused
    bench.importer.progress = .sample(.failed(.opencodeFailed, at: 5))
    let listing = RunningImport(label: "Listing sessions", timeLeft: nil, done: 0, total: nil)
    await bench.whileSeen {
      for start in [bench.history.tryAgain, bench.history.confirmDays] {
        bench.givesUp.value = false
        bench.history.askForDays()
        let calls = bench.importer.calls.count
        var shown: [RunningImport?] = []
        let press = Task { await start() }
        let watch = Task {
          while !Task.isCancelled {
            shown.append(bench.history.running)
            await Task.yield()
          }
        }
        await until { bench.importer.calls.count > calls }
        if !isRefused { #expect(bench.history.running == listing && !bench.history.canImport) }
        bench.givesUp.value = true
        await press.value
        watch.cancel()
        #expect(shown.contains(listing))
        #expect(bench.history.running == nil && bench.history.failure != nil && bench.history.canImport)
      }
    }
  }

  @Test func anOlderReadDoesNotReplaceANewerOne() async {
    let bench = MaintenanceBench()
    bench.imports.firstReadIsHeld.value = true
    let older = Task { await bench.history.look() }
    await until { bench.imports.reads.value == 1 }
    bench.imports.records.value = .success([ImportRecord(range: Self.range, sessionIDs: ["a"])])
    let newer = Task { await bench.history.look() }
    try? await Task.sleep(for: .milliseconds(50))
    bench.imports.firstReadIsHeld.value = false
    await older.value
    await newer.value
    #expect(bench.history.last?.result == "1 session imported")
  }

  @Test func leavingThePaneStopsNothing() async {
    let bench = MaintenanceBench()
    bench.importer.progress = .sample(done: 1, total: 5)
    await bench.whileSeen {}
    #expect(bench.importer.calls.isEmpty)
    bench.importer.progress = .sample(done: 4, total: 5)
    await bench.whileSeen {
      await until { bench.history.running?.done == 4 }
      #expect(bench.history.running?.done == 4)
    }
  }

  @Test func afterItTheLastRecordShowsWithItsCountItsDaysAndWhatWasSkipped() async {
    let bench = MaintenanceBench()
    bench.importer.progress = .sample(done: 4, total: 5)
    await bench.whileSeen {
      bench.imports.records.value = .success([
        ImportRecord(range: TimeRange(start: 0, end: 1), sessionIDs: ["x"]),
        ImportRecord(range: Self.range, sessionIDs: ["a", "b"]),
      ])
      bench.importer.progress = finished(skipped: [.commandFailed: 1200, .unexpectedOutput: 0])
      await until { bench.history.last != nil }
      #expect(bench.history.last?.result == "2 sessions imported")
      #expect(bench.history.last?.days == "1 Jan 2026 – 9 Jan 2026")
      #expect(
        bench.history.last?.skipped == [SkippedSessions(reason: "opencode could not give them.", count: "1,200")])
      #expect(bench.history.running == nil && bench.history.canImport)
    }
  }

  @Test func withNothingSkippedThereAreNoReasons() async {
    let bench = MaintenanceBench()
    bench.imports.records.value = .success([ImportRecord(range: Self.range, sessionIDs: ["a", "b"])])
    bench.importer.progress = finished()
    await bench.whileSeen {
      await until { bench.history.last != nil }
      #expect(bench.history.last?.skipped == [])
    }
  }

  @Test func everyReasonHasItsOwnWords() async {
    let bench = MaintenanceBench()
    bench.imports.records.value = .success([ImportRecord(range: Self.range, sessionIDs: ["a", "b"])])
    bench.importer.progress = finished(skipped: [.commandFailed: 1, .unexpectedOutput: 2])
    await bench.whileSeen {
      await until { bench.history.last != nil }
      let skipped = bench.history.last?.skipped ?? []
      #expect(skipped.map(\.count) == ["1", "2"])
      #expect(Set(skipped.map(\.reason)).count == ImportSkipReason.allCases.count)
    }
  }

  @Test func afterARestartTheRecordShowsWithoutReasons() async {
    let bench = MaintenanceBench()
    let oneDay = TimeRange(start: Self.range.start, end: Self.range.start + Self.day)
    bench.imports.records.value = .success([ImportRecord(range: oneDay, sessionIDs: ["a"])])
    #expect(bench.history.last == nil && bench.history.detail == nil)
    await bench.history.look()
    #expect(bench.history.last == LastImport(result: "1 session imported", days: "1 Jan 2026", skipped: []))
  }

  @Test func withoutARecordItSaysSo() async {
    let bench = MaintenanceBench()
    await bench.history.look()
    #expect(bench.history.last == nil && bench.history.detail == "No import yet")
  }

  @Test func recordsThatCannotBeReadShowAnError() async {
    let bench = MaintenanceBench()
    bench.imports.records.value = .failure(SampleError("disk full"))
    await bench.history.look()
    #expect(bench.history.detail == nil)
    #expect(
      bench.history.problem == Explanation(text: "The last import could not be read.", technical: "disk full"))
  }

  @Test func aFailedImportIsTriedAgainOnceWithTheSameRange() async {
    let bench = MaintenanceBench()
    let failed = ImportProgress.sample(.failed(.opencodeFailed, at: 5))
    bench.importer.progress = failed
    await bench.whileSeen {
      #expect(bench.history.failure?.text.hasPrefix("The import did not finish.") == true)
      let presses = (0..<2).map { _ in Task { await bench.history.tryAgain() } }
      await until { !bench.importer.calls.isEmpty }
      try? await Task.sleep(for: .milliseconds(30))
      #expect(bench.importer.calls == [.start(failed.range)])
      #expect(!bench.history.canImport)
      bench.importer.progress = .sample(.listing)
      await until { bench.history.running != nil }
      #expect(bench.history.failure == nil)
      for press in presses { press.cancel() }
    }
  }

  private nonisolated static let laterRange = TimeRange(start: 86_400_000, end: 172_800_000)

  private func ended(_ range: TimeRange, _ phase: ImportPhase) -> ImportProgress {
    ImportProgress(
      range: range, phase: phase, sessionsDone: 1, sessionsTotal: 1, sessionsSkipped: 0, recent: [], secondsLeft: nil)
  }

  private func leaveAFailure(_ bench: MaintenanceBench) async -> ImportProgress {
    let failed = ImportProgress.sample(.failed(.opencodeFailed, at: 5))
    bench.importer.progress = failed
    await bench.whileSeen {}
    #expect(bench.history.failure != nil)
    return failed
  }

  @Test(arguments: [true, false])
  func afterANewerImportFinishedAPressStartsNothing(ofTheSameRange: Bool) async {
    let bench = MaintenanceBench()
    let range = await leaveAFailure(bench).range
    let newer = ofTheSameRange ? range : Self.laterRange
    let summary = ImportSummary(range: newer, sessionsStored: 1, observationsStored: 1, skipped: [:])
    bench.importer.progress = ended(newer, .finished(summary, at: 6))
    await bench.history.tryAgain()
    #expect(bench.importer.calls.isEmpty)
    #expect(bench.history.failure == nil && bench.history.canImport)
  }

  @Test func afterANewerImportFailedOnlyTheNextPressStartsAndItsRange() async {
    let bench = MaintenanceBench()
    _ = await leaveAFailure(bench)
    bench.importer.progress = ended(Self.laterRange, .failed(.storeFailed, at: 6))
    await bench.history.tryAgain()
    #expect(bench.importer.calls.isEmpty)
    await bench.history.tryAgain()
    #expect(bench.importer.calls == [.start(Self.laterRange)])
  }

  @Test func aStartThatTellsNoProgressGivesTheButtonsBack() async {
    let bench = MaintenanceBench()
    bench.importer.progress = .sample(.failed(.opencodeFailed, at: 5))
    await bench.whileSeen {
      bench.history.askForDays()
      let confirmed = Task { await bench.history.confirmDays() }
      await until { bench.importer.calls.count == 1 }
      #expect(!bench.history.canImport)
      bench.givesUp.value = true
      await confirmed.value
      #expect(bench.history.canImport)
      await bench.history.tryAgain()
      #expect(bench.importer.calls.count == 2 && bench.history.canImport)
    }
  }

  @Test func comingBackToThePaneDuringAStartDoesNotGiveTheButtonsBack() async {
    let bench = MaintenanceBench()
    _ = await leaveAFailure(bench)
    bench.givesUp.value = false
    let pressed = Task { await bench.history.tryAgain() }
    await until { bench.importer.calls.count == 1 }
    let following = Task { await bench.history.follow() }
    try? await Task.sleep(for: .milliseconds(30))
    #expect(!bench.history.canImport)
    bench.importer.progress = .sample(.listing)
    await until { bench.history.running != nil }
    bench.givesUp.value = true
    await pressed.value
    following.cancel()
    await following.value
  }

  @Test func withoutAFailureNothingIsTriedAgain() async {
    let bench = MaintenanceBench()
    for progress in [nil, .sample(.listing), finished()] as [ImportProgress?] {
      bench.importer.progress = progress
      await bench.whileSeen { await bench.history.tryAgain() }
    }
    #expect(bench.importer.calls.isEmpty)
  }

  @Test func everyFailureHasItsOwnWords() async {
    var texts: Set<String> = []
    for failure in [ImportFailure.nothingToCover, .opencodeFailed, .storeFailed, .stopped] {
      let bench = MaintenanceBench()
      bench.importer.progress = .sample(.failed(failure, at: 5))
      await bench.whileSeen { texts.insert(bench.history.failure?.text ?? "") }
    }
    #expect(texts.count == 4 && texts.allSatisfy { $0.hasPrefix("The import did not finish. ") })
  }
}
