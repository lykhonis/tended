import Testing
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct AssignEffectRefusedTests {
  private func benchWithAnExclusion() -> AssignEffectBench {
    var day = InventedDay.ofWork()
    day.corrections = [AssignEffectBench().actions.exclusion(of: .session("ses-notes"))]
    return AssignEffectBench(day)
  }

  private func change(_ name: String, in bench: AssignEffectBench) {
    switch name {
    case "added": bench.corrections.stored.update { $0.append(bench.actions.exclusion(of: .session("ses-copy"))) }
    case "reverted": bench.corrections.stored.update { $0[0] = $0[0].reverted(at: 1) }
    default: bench.corrections.config.value = ConfigHistory(versions: [])
    }
  }

  @Test(arguments: [
    ("added", AssignEffect.Refusal.correctionsChanged), ("reverted", .correctionsChanged),
    ("configuration", .configChanged),
  ])
  func aChangeAfterTheLoadRefusesTheAssignment(name: String, refusal: AssignEffect.Refusal) async throws {
    let bench = benchWithAnExclusion()
    let (asked, _) = try #require(await bench.untilReady(bench.assignment()))
    change(name, in: bench)
    let stored = bench.corrections.stored.value
    await bench.effect.assign()
    #expect(bench.effect.state == .refused(asked, refusal) && bench.effect.failure == nil)
    #expect(bench.corrections.stored.value == stored && bench.corrections.calls.value.count == 1)

    await bench.effect.assign()
    await bench.effect.undo()
    #expect(bench.effect.state == .refused(asked, refusal) && bench.corrections.calls.value.count == 1)
    bench.effect.cancel()
    #expect(bench.effect.state == .idle && bench.corrections.stored.value == stored)
  }

  @Test func aNewAskShowsTheEffectAmongThePresentCorrections() async throws {
    let bench = AssignEffectBench()
    _ = try #require(await bench.untilReady(bench.assignment()))
    let other = bench.actions.assignment(of: .session("ses-notes"), to: "client-b")
    bench.corrections.stored.value = [other]
    await bench.effect.assign()
    bench.loader.day.update { $0.corrections = [other] }
    bench.now.value += 1000

    let correction = bench.assignment()
    let (asked, effect) = try #require(await bench.untilReady(correction))
    var day = bench.loader.day.value
    let before = Calculation.run(day.input(now: bench.now.value))
    day.corrections = [other, correction]
    let after = Calculation.run(day.input(now: bench.now.value))
    #expect(effect.lines.map(\.difference) == Billing.differences(before: before.lines, after: after.lines))
    await bench.effect.assign()
    #expect(bench.effect.state == .assigned(asked) && bench.corrections.stored.value == [other, correction])
  }

  @Test func aRefusalStaysForAPlaceThatWentAway() async throws {
    let bench = AssignEffectBench()
    let (asked, _) = try #require(await bench.untilReady(bench.assignment()))
    change("added", in: bench)
    await bench.whileTheStoreIsHeld(bench.effect.assign) { bench.effect.cancel() }
    #expect(bench.effect.state == .refused(asked, .correctionsChanged) && bench.effect.failure == nil)
  }
}
