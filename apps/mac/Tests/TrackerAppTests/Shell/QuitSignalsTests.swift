import Foundation
import Testing

@testable import TrackerApp

@MainActor @Suite struct QuitSignalsTests {
  @Test func aSignalThatArrivesOnAnotherThreadCallsBackOnTheMainThread() async {
    let calls = SharedValue(0)
    let signals = QuitSignals([SIGUSR1]) { calls.value += 1 }
    // `raise` sends the signal to the thread that calls it.
    await Task.detached { _ = raise(SIGUSR1) }.value
    await until { calls.value > 0 }
    #expect(calls.value == 1)
    withExtendedLifetime(signals) {}
  }
}
