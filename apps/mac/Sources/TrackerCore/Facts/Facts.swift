/// What the stored observations say, before any rule of the calculation.
public enum Facts {
  /// Without the live prompts and runs that a history import gives as well: those inside its range, of a session it
  /// returned. Everything else is kept.
  public static func effective(observations: [Observation], imports: [ImportRecord]) -> [Observation] {
    observations.filter { observation in
      guard observation.source != .historyImport, observation.isPromptOrRun, let sessionID = observation.sessionID
      else {
        return true
      }
      return !imports.contains { $0.range.contains(observation.at) && $0.sessionIDs.contains(sessionID) }
    }
  }

  public static func zones(observations: [Observation]) -> ZoneHistory {
    let zones = observations.filter { $0.data.kind == .timezoneChanged }.inOrder().compactMap {
      observation -> (Int64, String)? in
      guard case .timezoneChanged(let identifier) = observation.data else { return nil }
      return (observation.at, identifier)
    }
    let lastOfEachMoment = Dictionary(zones, uniquingKeysWith: { $1 })
    return ZoneHistory(changes: lastOfEachMoment.map { ZoneChange(at: $0.key, identifier: $0.value) })
  }

  /// The stretches in which the app was running, one for each run, in order. Stretches that touch stay apart, because
  /// a pin ends with the run it started in.
  public static func coverage(appRuns: [AppRun], now: Int64) -> [TimeRange] {
    // The app never runs twice at once, so only the run that started last can still be running.
    let lastStart = appRuns.map(\.startedAt).max()
    return appRuns.map { run in
      let isAlive = run.startedAt == lastStart && now - run.lastAliveAt <= Int64(SignOfLife.timeoutSeconds) * 1000
      return TimeRange(start: run.startedAt, end: run.stoppedAt ?? (isAlive ? now : run.lastAliveAt))
    }
    .filter { $0.start < $0.end }
    .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
  }
}

extension Observation {
  fileprivate var isPromptOrRun: Bool {
    switch data.kind {
    case .promptSent, .runStarted, .runAlive, .runEnded: true
    case .sessionSeen, .sessionRemoved, .responseFinished, .ownerAsked, .ownerAnswered, .resultViewed, .viewChanged,
      .viewAlive, .viewClosed, .spoolOpened, .spoolDropped, .spoolClosed, .inputMinute, .screenLocked, .screenUnlocked,
      .systemSlept, .systemWoke, .timezoneChanged, .pinStarted, .pinEnded, .pauseStarted, .pauseEnded:
      false
    }
  }
}
