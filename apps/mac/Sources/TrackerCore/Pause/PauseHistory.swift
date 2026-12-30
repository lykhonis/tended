/// The one place that decides when tracking is paused: from a `pause.started` to the next `pause.ended`.
public struct PauseHistory: Sendable {
  /// The kinds of observation that decide it. Every other kind is ignored.
  public static let kinds: Set<ObservationKind> = [.pauseStarted, .pauseEnded]

  private static let open = Int64.max

  private let pauses: [TimeRange]

  /// Reads the observations of `kinds` by time and then by identifier.
  public init(observations: [Observation]) {
    var pauses: [TimeRange] = []
    var started: Int64?
    for observation in observations.filter({ Self.kinds.contains($0.data.kind) }).inOrder() {
      switch (observation.data.kind, started) {
      case (.pauseStarted, nil):
        started = observation.at
      case (.pauseEnded, let start?):
        if start < observation.at {
          pauses.append(TimeRange(start: start, end: observation.at))
        }
        started = nil
      default:
        break
      }
    }
    if let started {
      pauses.append(TimeRange(start: started, end: Self.open))
    }
    self.pauses = pauses
  }

  /// The latest of the two kinds at or before `at` is a `pause.started`.
  public func isPaused(at: Int64) -> Bool {
    pauses.contains { $0.contains(at) }
  }

  /// The parts of the range in which tracking is paused.
  public func ranges(in range: TimeRange) -> [TimeRange] {
    pauses.compactMap { $0.intersection(range) }
  }
}
