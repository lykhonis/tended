import Testing
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct AssignEffectStoringTests {
  private static let failure = Explanation(
    text: "The assignment could not be stored.", technical: "database is locked")

  @Test func whileItIsStoredNothingElseHappens() async throws {
    let bench = AssignEffectBench()
    let correction = bench.assignment()
    let (asked, effect) = try #require(await bench.untilReady(correction))
    let input = bench.input
    await bench.whileTheStoreIsHeld(bench.effect.assign) {
      #expect(bench.effect.state == .storing(asked, effect))
      Task.immediate { await bench.effect.assign() }
      Task.immediate { await bench.effect.undo() }
      bench.ask(bench.assignment(to: "client-a"))
      #expect(bench.effect.state == .storing(asked, effect))
    }
    #expect(bench.effect.state == .assigned(asked) && bench.effect.failure == nil)
    #expect(
      bench.corrections.calls.value == [
        .addBeside(correction, known: input.corrections, config: input.config)
      ])
    #expect(bench.corrections.stored.value == [correction] && bench.corrections.callsOnMainThread.value == 0)
    #expect(bench.loader.calls.value.count == 1)
  }

  @Test func anAssignmentWhosePlaceWentAwayIsStoredAndShowsNoMore() async throws {
    let bench = AssignEffectBench()
    let correction = bench.assignment()
    let (asked, effect) = try #require(await bench.untilReady(correction))
    await bench.whileTheStoreIsHeld(bench.effect.assign) {
      bench.effect.cancel()
      #expect(bench.effect.state == .storing(asked, effect))
    }
    #expect(bench.effect.state == .idle && bench.effect.failure == nil)
    #expect(bench.corrections.stored.value == [correction])
  }

  @Test(arguments: [false, true]) func aStoreThatThrowsShowsTheSameEffectAgain(placeGoesAway: Bool) async throws {
    let bench = AssignEffectBench()
    let (asked, effect) = try #require(await bench.untilReady(bench.assignment()))
    bench.corrections.failure.value = .inPlaceOfTheWrite
    await bench.whileTheStoreIsHeld(bench.effect.assign) { if placeGoesAway { bench.effect.cancel() } }
    #expect(bench.effect.state == .ready(asked, effect) && bench.effect.failure == Self.failure)
    #expect(bench.corrections.stored.value.isEmpty)

    bench.corrections.failure.value = nil
    await bench.whileTheStoreIsHeld(bench.effect.assign) { #expect(bench.effect.failure == nil) }
    #expect(bench.effect.state == .assigned(asked) && bench.effect.failure == nil)
    #expect(bench.corrections.stored.value == [asked.correction])
  }

  @Test func anAssignmentThatIsFoundStoredIsNoFailure() async throws {
    let bench = AssignEffectBench()
    let (asked, _) = try #require(await bench.untilReady(bench.assignment()))
    bench.corrections.failure.value = .afterTheWrite
    await bench.effect.assign()
    #expect(bench.effect.state == .assigned(asked) && bench.effect.failure == nil)
    #expect(bench.corrections.stored.value == [asked.correction])
  }

  @Test func anAssignmentWhoseAnswerWasLostIsStoredOnce() async throws {
    let bench = AssignEffectBench()
    let (asked, effect) = try #require(await bench.untilReady(bench.assignment()))
    bench.corrections.failure.value = .afterTheWrite
    bench.corrections.readsFail.value = true
    await bench.effect.assign()
    #expect(bench.effect.state == .ready(asked, effect) && bench.effect.failure == Self.failure)
    bench.corrections.failure.value = nil
    bench.corrections.readsFail.value = false
    await bench.effect.assign()
    #expect(bench.effect.state == .assigned(asked) && bench.effect.failure == nil)
    #expect(bench.corrections.stored.value == [asked.correction])
  }

  @Test func cancelStoresNothingAndTakesTheFailureAway() async throws {
    let bench = AssignEffectBench()
    _ = try #require(await bench.untilReady(bench.assignment()))
    bench.corrections.failure.value = .inPlaceOfTheWrite
    await bench.effect.assign()
    let calls = bench.corrections.calls.value.count
    bench.effect.cancel()
    #expect(bench.effect.state == .idle && bench.effect.failure == nil)
    await bench.effect.assign()
    #expect(bench.effect.state == .idle && bench.corrections.calls.value.count == calls)
  }
}
