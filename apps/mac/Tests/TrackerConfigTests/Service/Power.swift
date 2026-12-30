import Synchronization

struct Stopped: Error {}

/// The process that a service runs in. It can end between any two steps that change the store or the files; then nothing
/// that the service still tries has an effect.
final class Power: Sendable {
  private struct State {
    var isOn = true
    var lastStep: String?
    var stepsLeft: Int?
  }

  private let state = Mutex(State())

  var isOn: Bool { state.withLock { $0.isOn } }

  func cut() { state.withLock { $0.isOn = false } }

  /// Such as `store version`, `store undo`, `keep hash` and `write config.yaml`.
  func cut(after step: String) { state.withLock { $0.lastStep = step } }

  func cut(afterSteps count: Int) { state.withLock { $0.stepsLeft = count } }

  func run<Value>(_ step: String, _ work: () throws -> Value) throws -> Value {
    let isOn = state.withLock { state in
      if let left = state.stepsLeft {
        state.stepsLeft = left - 1
        if left == 0 { state.isOn = false }
      }
      return state.isOn
    }
    guard isOn else { throw Stopped() }
    let value = try work()
    let isStillOn = state.withLock { state in
      if state.lastStep == step { state.isOn = false }
      return state.isOn
    }
    guard isStillOn else { throw Stopped() }
    return value
  }
}
