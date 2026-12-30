import Synchronization
import TrackerCollect
import TrackerConfig

/// What the running parts of the recording report: what fails now, and that something was stored.
public final class RecordingActivity: Sendable {
  public enum Source: Hashable, Sendable {
    case spool(SpoolWork)
    case presence(PresenceWork)
    case config(ConfigSideWork)
    /// The part that reads the spool, or the one that watches the presence, has ended. It does not start again before
    /// the app does.
    case reader, monitor
    case sessions

    /// Whether something that is observed is lost or waits while this fails.
    fileprivate var losesSomething: Bool {
      switch self {
      case .spool(.listing), .spool(.reading), .reader, .monitor: true
      case .presence(.storage), .presence(.runningTime), .presence(.wakeTime): true
      case .spool(.listingAside), .spool(.positions), .spool(.cleaning), .spool(.status), .config, .sessions:
        false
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

  public func report(_ work: ConfigSideWork, _ outcome: Result<Void, any Error>) { report(.config(work), outcome) }

  func report(_ source: Source, _ outcome: Result<Void, any Error>) {
    switch outcome {
    case .failure(let error): failed(error, source)
    case .success: works(source)
    }
  }

  /// A failure that repeats is no change.
  public func failed(_ error: any Error, _ source: Source) {
    set(.of(error, otherwise: Self.text(source)), source)
  }

  /// The part ended although nobody stopped it.
  func ended(_ source: Source) { set(Explanation(text: Self.text(source)), source) }

  static func text(_ source: Source) -> String {
    switch source {
    case .spool(.positions), .spool(.cleaning): "opencode activity that is already stored could not be cleaned up."
    case .spool(.listingAside): "opencode activity that waits for a newer version of the app could not be read."
    case .spool(.status): "The state of the opencode activity could not be read."
    case .spool(.listing), .spool(.reading): "opencode activity could not be stored."
    case .presence(.storage): "Your presence could not be stored."
    case .reader: "opencode activity is no longer stored. Quit and open the app again."
    case .monitor: "Your presence is no longer stored. Quit and open the app again."
    case .presence(.runningTime): "The running time of the app could not be stored."
    case .presence(.wakeTime): "The time your Mac woke could not be read."
    case .sessions: "The sessions of today could not be read."
    case .config(.status): "The status file of the configuration could not be written."
    case .config(.schema), .config(.guide): "A file beside the configuration file could not be written."
    case .config(.keptHash): "The state of the configuration file could not be stored."
    }
  }

  private func set(_ explanation: Explanation, _ source: Source) {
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
