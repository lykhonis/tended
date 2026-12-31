import Foundation
import Testing

@testable import TrackerWindowProof

@Suite(.timeLimit(.minutes(1))) struct StopSignalsTests {
  @Test func aSignalCancelsTheWorkAndWaitsForItsEnd() async {
    let isStopped = await StopSignals.cancelling(on: [SIGUSR1]) {
      kill(getpid(), SIGUSR1)
      while !Task.isCancelled { await Task.yield() }
      return true
    }
    #expect(isStopped)
  }

  @Test func withoutASignalTheWorkEndsByItself() async {
    #expect(await StopSignals.cancelling(on: [SIGUSR2]) { !Task.isCancelled })
  }

  @Test func bothWaysToAskForAnEndAreHeard() {
    #expect(StopSignals.numbers == [SIGINT, SIGTERM])
  }
}
