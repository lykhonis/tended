import Testing
import TrackerCore

@testable import TrackerApp

/// What opencode said about the plugin holds as long as the process that said it.
@MainActor @Suite struct OpencodeProcessTests {
  private static let idle = SpoolStatus(folder: .ok, liveServerWriters: 0)
  private static let broken = PluginHealth.loadFailed(message: "no such export")

  @Test func anOpencodeThatStartsAfterTheAppIsAskedWithinAMinute() async {
    let bench = HealthBench(state: .notAsked, spool: Self.idle)
    bench.opencode.value = .success(nil)
    await bench.whileFollowing {
      await bench.model.check()
      for _ in 1...120 { await bench.minute() }
      #expect(bench.model.status == .known(.ready))
      #expect(bench.installer.calls == [.check])

      bench.opencode.value = .success(200)
      bench.installer.set { $0.check = .success(Self.broken) }
      await bench.minute()
      #expect(bench.model.status == .known(.plugin(Self.broken)))
      #expect(bench.installer.calls == [.check, .check])
    }
  }

  @Test(arguments: [true, false])
  func aNewOpencodeAfterACleanStopIsAskedWithinAMinute(theGapIsSeen: Bool) async {
    let bench = HealthBench(state: .installed)
    await bench.whileFollowing {
      await bench.model.check()
      bench.spool.value = Self.idle
      if theGapIsSeen {
        bench.opencode.value = .success(nil)
        bench.installer.set { $0.check = .success(.notAsked) }
        await bench.minute()
        #expect(bench.model.status == .known(.ready))
        #expect(bench.installer.calls.count == 2)
      }
      bench.opencode.value = .success(200)
      bench.installer.set { $0.check = .success(Self.broken) }
      await bench.minute()
      #expect(bench.model.status == .known(.plugin(Self.broken)))
      #expect(bench.installer.calls.count == (theGapIsSeen ? 3 : 2))
    }
  }

  @Test func anIdlePluginInTheSameOpencodeStaysCalmWithoutACheck() async {
    let bench = HealthBench(state: .installed)
    await bench.whileFollowing {
      await bench.model.check()
      bench.spool.value = Self.idle
      await bench.model.refresh()
      for _ in 1...120 { await bench.minute() }
      #expect(bench.model.status == .known(.ready))
      #expect(bench.installer.calls == [.check])
    }
  }

  @Test(arguments: [PluginHealth.notLoaded, .loading])
  func aNewOpencodeDoesNotWaitForTheRareChecks(state: PluginHealth) async {
    let bench = HealthBench(state: state, spool: Self.idle)
    await bench.whileFollowing {
      await bench.model.check()
      for _ in 1...20 { await bench.minute() }
      let before = bench.installer.calls.count
      bench.opencode.value = .success(200)
      bench.installer.set { $0.check = .success(Self.broken) }
      await bench.minute()
      #expect(bench.installer.calls.count == before + 1)
      #expect(bench.model.status == .known(.plugin(Self.broken)))
    }
  }

  @Test func aFaultOfAnOpencodeThatIsGoneGoesWithIt() async {
    let bench = HealthBench(state: Self.broken, spool: Self.idle)
    await bench.whileFollowing {
      await bench.model.check()
      bench.opencode.value = .success(nil)
      bench.installer.set { $0.check = .success(.notAsked) }
      await bench.minute()
      #expect(bench.model.status == .known(.ready))
    }
  }

  /// It is registered and did not answer, as while it starts.
  @Test func anOpencodeThatRunsAndWasNotAskedIsAskedAgain() async {
    let bench = HealthBench(state: .notAsked, spool: Self.idle)
    await bench.whileFollowing {
      await bench.model.check()
      bench.installer.set { $0.check = .success(Self.broken) }
      await bench.minute()
      #expect(bench.model.status == .known(.plugin(Self.broken)))
    }
  }

  @Test func aLookThatFailsIsNotTakenForAnOpencodeThatRests() async {
    let bench = HealthBench(state: .notAsked, spool: Self.idle)
    bench.opencode.value = .success(nil)
    await bench.whileFollowing {
      await bench.model.check()
      bench.opencode.value = .failure(SampleError("not readable"))
      bench.installer.set { $0.check = .failure(OpencodeError.unreadableRegistration(.notInKnownForm)) }
      await bench.minute()
      #expect(bench.model.status == .unknown)
      #expect(bench.model.summary?.title == "Not checked")
      for _ in 1...20 { await bench.minute() }

      bench.opencode.value = .success(nil)
      bench.installer.set { $0.check = .success(.notAsked) }
      await bench.minute()
      #expect(bench.model.status == .known(.ready))
    }
  }

  /// Its process is registered, so "Ready" would stand for "unknown".
  @Test func anOpencodeThatRunsAndDoesNotAnswerIsAskedEveryFiveMinutes() async {
    let bench = HealthBench(state: .notAsked, spool: Self.idle)
    await bench.whileFollowing {
      await bench.model.check()
      var checks: [Int] = []
      for minute in 1...30 {
        let before = bench.installer.calls.count
        await bench.minute()
        if bench.installer.calls.count > before { checks.append(minute) }
      }
      #expect(checks == [1, 2, 4, 8, 13, 18, 23, 28])
    }
  }

  @Test func theWaitOfAnotherStateDoesNotHoldUpAnOpencodeThatDoesNotAnswer() async {
    let bench = HealthBench(state: .notLoaded, spool: Self.idle)
    await bench.whileFollowing {
      await bench.model.check()
      for _ in 1...10 { await bench.minute() }
      bench.installer.set { $0.check = .success(.notAsked) }
      await bench.model.check()
      let before = bench.installer.calls.count
      for _ in 1...5 { await bench.minute() }
      #expect(bench.installer.calls.count > before)
    }
  }
}
