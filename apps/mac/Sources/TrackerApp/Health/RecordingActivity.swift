import Synchronization
import TrackerCollect

/// What the running parts of the recording report: what fails now, and that something was stored.
public final class RecordingActivity: Sendable {
  public enum Source: Hashable, Sendable {
    case spool(SpoolWork)
    case presence(PresenceWork)
    /// The part that reads the spool, or the one that watches the presence, has ended. It does not start again before
    /// the app does.
    case reader, monitor

    /// Whether something that is observed is lost or waits while this fails.
    fileprivate var losesSomething: Bool {
      switch self {
      case .spool(.listing), .spool(.reading), .reader, .monitor: true
      case .presence(.storage), .presence(.runningTime), .presence(.wakeTime): true
      case .spool(.listingAside), .spool(.positions), .spool(.cleaning), .spool(.status), .presence(.pauses): false
      }
    }
  }

  /// Gives an element after something changed. Changes that come while the last element is not yet taken give one more.
  let changes: AsyncStream<Void>
  private let changed: AsyncStream<Void>.Continuation
  private let failing = Mutex<[Source: Explanation]>([:])

  public init() {
    (changes, changed) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
  }

  /// Each failure that lasts, once.
  var failures: [Explanation] {
    Set(failing.withLock { $0.values }).sorted { ($0.text, $0.technical ?? "") < ($1.text, $1.technical ?? "") }
  }

  /// Whether nothing that is observed is lost or waits because of a failure.
  var isStoring: Bool { !failing.withLock { $0.keys.contains(where: \.losesSomething) } }

  /// Takes how a work of the monitor went.
  public func report(_ work: PresenceWork, _ outcome: Result<Void, any Error>) {
    report(.presence(work), outcome)
    if case .success = outcome, work == .storage { stored() }
  }

  /// Takes how a work of the spool reader went.
  public func report(_ work: SpoolWork, _ outcome: Result<Void, any Error>) { report(.spool(work), outcome) }

  private func report(_ source: Source, _ outcome: Result<Void, any Error>) {
    switch outcome {
    case .failure(let error): failed(error, source)
    case .success: works(source)
    }
  }

  /// A failure that repeats is no change.
  public func failed(_ error: any Error, _ source: Source) {
    let text =
      switch source {
      case .spool(.positions), .spool(.cleaning): "opencode activity that is already stored could not be cleaned up."
      case .spool(.listingAside): "opencode activity that waits for a newer version of the app could not be read."
      case .spool(.status): "The state of the opencode activity could not be read."
      case .spool(.listing), .spool(.reading), .reader: "opencode activity could not be stored."
      case .presence(.storage), .monitor: "Your presence could not be stored."
      case .presence(.runningTime): "The running time of the app could not be stored."
      case .presence(.pauses): "Your pauses could not be read."
      case .presence(.wakeTime): "The time your Mac woke could not be read."
      }
    let explanation = Explanation.of(error, otherwise: text)
    let isNew = failing.withLock { $0.updateValue(explanation, forKey: source) != explanation }
    if isNew { changed.yield() }
  }

  /// There is something new to show.
  public func stored() { changed.yield() }

  /// The source works again.
  func works(_ source: Source) {
    if failing.withLock({ $0.removeValue(forKey: source) }) != nil { changed.yield() }
  }
}
