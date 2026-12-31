import Observation
import Testing

@testable import TrackerApp

@MainActor @Observable private final class ChangingFacts {
  var value: MenuBarMotion.Facts

  init(_ value: MenuBarMotion.Facts) { self.value = value }
}

@MainActor private final class Reads {
  private(set) var started = 0
  private(set) var ended = 0
  var areHeld = false

  func read() async {
    started += 1
    while areHeld, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
    ended += 1
  }
}

@MainActor @Suite struct MenuBarFollowerTests {
  private let fakes = MenuBarFakes()
  private let facts = ChangingFacts(.sample())
  private let reads = Reads()
  private let follower: MenuBarFollower

  init() {
    follower = MenuBarFollower(
      ticker: fakes.ticker, facts: { [facts] in facts.value }, readSessions: { [reads] in await reads.read() },
      wait: fakes.wait.wait)
  }

  private func whileFollowing(_ steps: () async -> Void) async {
    let following = Task { [follower] in await follower.follow() }
    await steps()
    reads.areHeld = false
    following.cancel()
    await following.value
  }

  private func untilTheFirstReadIsOver() async {
    await until { reads.ended == 1 }
    await until { fakes.wait.underWay == [MenuBarMotion.readSpacing, MenuBarMotion.rereadAfter] }
    #expect(reads.started == 1 && reads.ended == 1)
  }

  private func endTheSpacing() async {
    await fakes.wait.end(MenuBarMotion.readSpacing)
    await settle()
  }

  private func settle() async { try? await Task.sleep(for: .milliseconds(40)) }

  @Test func theTickerStartsWhenTheFactsComeToMove() async {
    facts.value = .sample(agentWorks: false)
    await whileFollowing {
      await untilTheFirstReadIsOver()
      #expect(!fakes.ticker.calls.contains(.start))
      facts.value = .sample()
      await until { fakes.ticker.isTicking }
      #expect(fakes.ticker.isTicking)
    }
  }

  @Test(arguments: [
    MenuBarMotion.Facts.sample(indicator: .ready), .sample(agentWorks: false), .sample(animates: false),
    .sample(reducesMotion: true), .sample(isPopoverOpen: true),
  ])
  func theTickerStopsWhenOneFactEndsTheMotion(ending: MenuBarMotion.Facts) async {
    await whileFollowing {
      await until { fakes.ticker.isTicking }
      #expect(fakes.ticker.isTicking)
      facts.value = ending
      await until { !fakes.ticker.isTicking }
      #expect(!fakes.ticker.isTicking)
    }
  }

  @Test func oneReadStartsAtOnce() async {
    await whileFollowing {
      await untilTheFirstReadIsOver()
      await settle()
      #expect(reads.started == 1)
      #expect(fakes.wait.asked.sorted() == [MenuBarMotion.readSpacing, MenuBarMotion.rereadAfter])
    }
  }

  @Test func aChangeAfterTheSpacingGivesOneRead() async {
    await whileFollowing {
      await untilTheFirstReadIsOver()
      await endTheSpacing()
      #expect(reads.started == 1)
      follower.stored()
      await until { reads.started == 2 }
      await settle()
      #expect(reads.started == 2)
    }
  }

  @Test func changesInsideTheSpacingGiveOneReadWhenItIsOver() async {
    await whileFollowing {
      await untilTheFirstReadIsOver()
      for _ in 1...3 { follower.stored() }
      await settle()
      #expect(reads.started == 1)
      await endTheSpacing()
      await until { reads.started == 2 }
      await endTheSpacing()
      #expect(reads.started == 2)
    }
  }

  @Test func noReadStartsWhileOneRuns() async {
    reads.areHeld = true
    await whileFollowing {
      await until { reads.started == 1 }
      await endTheSpacing()
      follower.stored()
      await settle()
      #expect(reads.started == 1 && reads.ended == 0)
      reads.areHeld = false
      await until { reads.started == 2 }
      #expect(reads.started == 2)
    }
  }

  @Test func withoutAChangeTheSessionsAreReadAgainAfterAWhile() async {
    await whileFollowing {
      await untilTheFirstReadIsOver()
      await endTheSpacing()
      await fakes.wait.end(MenuBarMotion.rereadAfter)
      await until { reads.started == 2 }
      #expect(reads.started == 2)
    }
  }

  @Test func aReadThatChangesNothingStartsTheTickerAgain() async {
    await whileFollowing {
      await untilTheFirstReadIsOver()
      await endTheSpacing()
      fakes.ticker.forgetCalls()
      follower.stored()
      await until { reads.ended == 2 && !fakes.ticker.calls.isEmpty }
      #expect(reads.ended == 2 && !fakes.ticker.calls.isEmpty && !fakes.ticker.calls.contains(.stop))
    }
  }

  @Test func nothingIsReadWhileNoAgentIsWaitedFor() async {
    facts.value = .sample(isPopoverOpen: true)
    await whileFollowing {
      await until { fakes.ticker.calls.contains(.stop) }
      follower.stored()
      await settle()
      #expect(reads.started == 0 && fakes.wait.asked.isEmpty)
    }
  }

  @Test func aWaitUnderWayIsGivenUpWhenNoAgentIsWaitedForAnyMore() async {
    await whileFollowing {
      await untilTheFirstReadIsOver()
      follower.stored()
      facts.value = .sample(animates: false)
      await until { fakes.wait.underWay.isEmpty }
      await settle()
      #expect(fakes.wait.underWay.isEmpty && reads.started == 1)
    }
  }

  @Test func theSpacingHoldsWhenAnAgentIsWaitedForAgainAtOnce() async {
    let beforeTheFirstRead = ContinuousClock.now
    await whileFollowing {
      await untilTheFirstReadIsOver()
      facts.value = .sample(isPopoverOpen: true)
      await until { fakes.wait.underWay.isEmpty }
      facts.value = .sample()
      await until { fakes.wait.asked.count >= 3 }
      let started = reads.started
      let isInsideTheSpacing = beforeTheFirstRead.duration(to: .now) < MenuBarMotion.readSpacing
      #expect(started == 1 || !isInsideTheSpacing)
      if started == 1 { await fakes.wait.end(fakes.wait.asked[2]) }
      await until { reads.started == 2 }
      #expect(reads.started == 2)
    }
  }

  @Test func afterTheEndTheTickerIsStoppedAndNothingIsRead() async {
    await whileFollowing {
      await untilTheFirstReadIsOver()
      await endTheSpacing()
      #expect(fakes.ticker.isTicking)
    }
    #expect(!fakes.ticker.isTicking)
    follower.stored()
    await until { fakes.wait.underWay.isEmpty }
    await settle()
    #expect(reads.started == 1 && fakes.wait.underWay.isEmpty)
  }

  @Test func aReadThatEndsAfterTheEndStartsNothing() async {
    reads.areHeld = true
    let following = Task { [follower] in await follower.follow() }
    await until { reads.started == 1 }
    following.cancel()
    await following.value
    reads.areHeld = false
    await until { reads.ended == 1 }
    await settle()
    #expect(!fakes.ticker.isTicking && reads.started == 1)
  }
}
