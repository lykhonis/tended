import Foundation

/// Calls back on the main thread when the system or a terminal asks the app to end.
public final class QuitSignals {
  private let sources: [any DispatchSourceSignal]

  public init(_ numbers: [Int32] = [SIGINT, SIGTERM, SIGHUP], onSignal: @escaping @MainActor () -> Void) {
    sources = numbers.map { number in
      signal(number, doNothing)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
      source.setEventHandler { MainActor.assumeIsolated(onSignal) }
      source.activate()
      return source
    }
  }

  deinit { for source in sources { source.cancel() } }
}

/// An ignored signal would stay ignored in every program the app starts. One with a handler does not. The system calls
/// it on any thread, so it must belong to no actor.
private nonisolated func doNothing(_ number: Int32) {}
