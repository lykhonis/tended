/// When which client was pinned. A pin is on until the next pin, an unpin, a lock, a sleep, or the end of the app's
/// run in which it started.
struct PinHistory {
  struct Pin {
    let observationID: String
    let target: Target
    let range: TimeRange
  }

  /// In order, without overlaps.
  private let pins: [Pin]

  init(observations: [Observation], coverage: [TimeRange]) {
    let changes = observations.filter(\.startsOrEndsPin).inOrder()
    pins = zip(changes, changes.dropFirst().map(\.at) + [.max]).compactMap { change, nextChange in
      guard case .pinStarted(let clientID, let projectID) = change.data,
        let runEnd = coverage.endOfAppRun(at: change.at)
      else { return nil }
      return Pin(
        observationID: change.id, target: .client(clientID: clientID, projectID: projectID),
        range: TimeRange(start: change.at, end: min(nextChange, runEnd)))
    }
  }

  func pin(at moment: Int64) -> Pin? {
    pins.last(atOrBefore: moment, by: \.range.start).flatMap { $0.range.contains(moment) ? $0 : nil }
  }
}

extension [TimeRange] {
  /// The end of the app's run that contains the moment, of several the first; nil when the app was not running.
  func endOfAppRun(at moment: Int64) -> Int64? {
    filter { $0.contains(moment) }.map(\.end).min()
  }
}

extension Observation {
  fileprivate var startsOrEndsPin: Bool {
    switch data {
    case .pinStarted, .pinEnded, .screenLocked, .systemSlept: true
    case .sessionSeen, .sessionRemoved, .promptSent, .runStarted, .runAlive, .runEnded, .responseFinished, .ownerAsked,
      .ownerAnswered, .resultViewed, .viewChanged, .viewAlive, .viewClosed, .spoolOpened, .spoolDropped, .spoolClosed,
      .inputMinute, .screenUnlocked, .systemWoke, .timezoneChanged, .pauseStarted, .pauseEnded:
      false
    }
  }
}
