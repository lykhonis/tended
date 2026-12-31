import Synchronization

@testable import TrackerWindowProof

final class FakeProcesses: Sendable {
  private struct State {
    var startTimes: [Int32: Int64] = [:]
    var handlers: [Int32: [@Sendable () -> Void]] = [:]
  }

  private let state = Mutex(State())

  init(_ startTimes: [Int32: Int64] = [:]) {
    state.withLock { $0.startTimes = startTimes }
  }

  var table: ProcessTable {
    ProcessTable(
      startTime: { processID in self.state.withLock { $0.startTimes[processID] } },
      whenEnded: { processID, handler in self.state.withLock { $0.handlers[processID, default: []].append(handler) } })
  }

  func start(_ processID: Int32, at time: Int64) {
    state.withLock { $0.startTimes[processID] = time }
  }

  func end(_ processID: Int32) {
    _ = state.withLock { $0.startTimes.removeValue(forKey: processID) }
  }

  func tellFirstEnd(of processID: Int32) {
    state.withLock { $0.handlers[processID]?.removeFirst() }?()
  }
}
