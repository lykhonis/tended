import TrackerCore

func stretch(_ start: Moment, _ end: Moment) -> TimeRange {
  TimeRange(start: start.milliseconds, end: end.milliseconds)
}

extension [AgentRun] {
  func ranges(of session: String) -> [TimeRange] {
    filter { $0.sessionID == session }.map(\.range)
  }
}

extension GlobalSettings {
  static func limitingRuns(to seconds: Int) -> GlobalSettings {
    GlobalSettings(
      idleAfterSeconds: defaults.idleAfterSeconds, attendedWaitLimitSeconds: defaults.attendedWaitLimitSeconds,
      readingSecondsPer1000Tokens: defaults.readingSecondsPer1000Tokens,
      readingLimitSeconds: defaults.readingLimitSeconds, agentRunLimitSeconds: seconds,
      roundingStepMinutes: defaults.roundingStepMinutes, roundingMode: defaults.roundingMode)
  }
}
