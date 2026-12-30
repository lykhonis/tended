import Synchronization

/// The changes of a folder, in order, for the listener that came last. It knows when the listener has dealt with them
/// all, because the listener then asks for the next one.
final class ChangeFeed: Sendable {
  private let latest = Mutex<Channel?>(nil)

  func open() -> AsyncStream<Set<String>> {
    let channel = Channel()
    let earlier = latest.withLock { latest in
      defer { latest = channel }
      return latest
    }
    earlier?.close()
    return AsyncStream(unfolding: { await channel.next() }, onCancel: { channel.close() })
  }

  func close() { latest.withLock { $0 }?.close() }

  func add(_ names: Set<String>) { latest.withLock { $0 }?.add(names) }

  var isOpen: Bool { latest.withLock { $0 }?.isOpen ?? false }

  /// Returns when nobody listens any more.
  func closed() async { await latest.withLock { $0 }?.closed() }

  /// Returns when the listener has dealt with every change so far. At once when nobody listens.
  func taken() async { await latest.withLock { $0 }?.taken() }

  private final class Channel: Sendable {
    private struct State {
      var isOpen = true
      var queued: [Set<String>] = []
      var listener: CheckedContinuation<Set<String>?, Never>?
      var waiting: [CheckedContinuation<Void, Never>] = []
      var waitingForClose: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    var isOpen: Bool { state.withLock { $0.isOpen } }

    func closed() async {
      await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in
          let isWaiting = state.withLock { state in
            guard state.isOpen, !Task.isCancelled else { return false }
            state.waitingForClose.append(continuation)
            return true
          }
          if !isWaiting { continuation.resume() }
        }
      } onCancel: {
        let waiting = state.withLock { state in
          defer { state.waitingForClose = [] }
          return state.waitingForClose
        }
        for waiter in waiting { waiter.resume() }
      }
    }

    func close() {
      let (listener, waiting) = state.withLock { state in
        defer { state = State(isOpen: false) }
        return (state.listener, state.waiting + state.waitingForClose)
      }
      listener?.resume(returning: nil)
      for waiter in waiting { waiter.resume() }
    }

    func add(_ names: Set<String>) {
      let listener = state.withLock { state -> CheckedContinuation<Set<String>?, Never>? in
        guard state.isOpen else { return nil }
        defer { state.listener = nil }
        if state.listener == nil { state.queued.append(names) }
        return state.listener
      }
      listener?.resume(returning: names)
    }

    func taken() async {
      await withCheckedContinuation { continuation in
        let isDone = state.withLock { state in
          guard state.isOpen, state.listener == nil else { return true }
          state.waiting.append(continuation)
          return false
        }
        if isDone { continuation.resume() }
      }
    }

    func next() async -> Set<String>? {
      await withCheckedContinuation { continuation in
        let (names, isOver, waiting) = state.withLock {
          state -> (Set<String>?, Bool, [CheckedContinuation<Void, Never>]) in
          guard state.isOpen else { return (nil, true, []) }
          guard state.queued.isEmpty else { return (state.queued.removeFirst(), true, []) }
          state.listener = continuation
          defer { state.waiting = [] }
          return (nil, false, state.waiting)
        }
        for waiter in waiting { waiter.resume() }
        if isOver { continuation.resume(returning: names) }
      }
    }
  }
}
