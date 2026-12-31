import Testing
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct AssignEffectRevertingTests {
  private static let failure = Explanation(
    text: "The assignment could not be undone.", technical: "database is locked")

  @Test(arguments: [false, true]) func whileItIsRevertedNothingElseHappens(placeGoesAway: Bool) async throws {
    let bench = AssignEffectBench()
    let asked = try #require(await bench.untilAssigned(bench.assignment()))
    #expect(bench.effect.state == .assigned(asked))
    bench.now.value += 1000
    await bench.whileTheStoreIsHeld(bench.effect.undo) {
      #expect(bench.effect.state == .reverting(asked))
      Task.immediate { await bench.effect.undo() }
      Task.immediate { await bench.effect.assign() }
      bench.ask(bench.assignment(to: "client-a"))
      if placeGoesAway { bench.effect.cancel() }
      #expect(bench.effect.state == .reverting(asked))
    }
    #expect(bench.effect.state == .idle && bench.effect.failure == nil)
    #expect(bench.corrections.calls.value.dropFirst() == [.revert(asked.correction.id, at: bench.now.value)])
    #expect(bench.corrections.stored.value == [asked.correction.reverted(at: bench.now.value)])
    #expect(bench.corrections.callsOnMainThread.value == 0)
  }

  @Test(arguments: [false, true]) func aRevertThatThrowsOffersUndoAgain(placeGoesAway: Bool) async throws {
    let bench = AssignEffectBench()
    let asked = try #require(await bench.untilAssigned(bench.assignment()))
    bench.corrections.failure.value = .inPlaceOfTheWrite
    await bench.whileTheStoreIsHeld(bench.effect.undo) { if placeGoesAway { bench.effect.cancel() } }
    #expect(bench.effect.state == .assigned(asked) && bench.effect.failure == Self.failure)
    #expect(bench.corrections.stored.value == [asked.correction])

    bench.corrections.failure.value = nil
    await bench.whileTheStoreIsHeld(bench.effect.undo) { #expect(bench.effect.failure == nil) }
    #expect(bench.effect.state == .idle && bench.effect.failure == nil)
  }

  @Test func whatWasRememberedOfAPlaceEndsWithItsWrite() async throws {
    let bench = AssignEffectBench()
    _ = try #require(await bench.untilAssigned(bench.assignment()))
    await bench.whileTheStoreIsHeld(bench.effect.undo) { bench.effect.cancel() }
    let stored = bench.corrections.stored.value
    bench.loader.day.update { $0.corrections = stored }
    let asked = try #require(await bench.untilAssigned(bench.assignment(of: "ses-notes")))
    #expect(bench.effect.state == .assigned(asked))
  }

  @Test func aRevertThatIsFoundDoneIsNoFailure() async throws {
    let bench = AssignEffectBench()
    let asked = try #require(await bench.untilAssigned(bench.assignment()))
    bench.corrections.failure.value = .afterTheWrite
    await bench.effect.undo()
    #expect(bench.effect.state == .idle && bench.effect.failure == nil)
    #expect(bench.corrections.stored.value == [asked.correction.reverted(at: bench.now.value)])
  }

  @Test func aRevertWhoseAnswerWasLostIsDoneOnce() async throws {
    let bench = AssignEffectBench()
    let asked = try #require(await bench.untilAssigned(bench.assignment()))
    bench.corrections.failure.value = .afterTheWrite
    bench.corrections.readsFail.value = true
    let moment = bench.now.value
    await bench.effect.undo()
    #expect(bench.effect.state == .assigned(asked) && bench.effect.failure == Self.failure)
    bench.corrections.failure.value = nil
    bench.corrections.readsFail.value = false
    bench.now.value += 1000
    await bench.effect.undo()
    #expect(bench.effect.state == .idle && bench.effect.failure == nil)
    #expect(bench.corrections.stored.value == [asked.correction.reverted(at: moment)])
  }

  @Test func cancelLeavesTheAssignmentStored() async throws {
    let bench = AssignEffectBench()
    let asked = try #require(await bench.untilAssigned(bench.assignment()))
    bench.effect.cancel()
    #expect(bench.effect.state == .idle)
    await bench.effect.undo()
    #expect(bench.corrections.stored.value == [asked.correction] && bench.corrections.calls.value.count == 1)
  }

  @Test func anAskReplacesWhatWasAssigned() async throws {
    let bench = AssignEffectBench()
    _ = try #require(await bench.untilAssigned(bench.assignment()))
    let next = bench.assignment(of: "ses-notes")
    bench.ask(next)
    #expect(bench.effect.state == .loading(.init(correction: next, sessionTitle: "Tidy up")))
    #expect(bench.corrections.calls.value.count == 1)
  }
}
