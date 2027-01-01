/// What a calculation gives for its range.
public struct CalculationResult: Sendable, Equatable, Codable {
  /// Those with attention or agent time in the range, and their top-level sessions.
  public let sessions: [SessionInfo]
  public let attention: [AttentionSegment]
  public let agentRuns: [AgentRun]
  public let clock: [ClockSegment]
  public let lines: [ReportLine]
  /// One for each local day of the range that has such time, in the order of the days.
  public let unassigned: [UnassignedDay]
  public let places: [PlaceDay]
  public let windows: [WindowStretch]
  /// First seen first, then by identifier. Their titles are on none of the lines.
  public let sharedSessions: [SharedSession]
  /// At `now` of the input, also when that is outside the range.
  public let now: NowState

  public init(
    sessions: [SessionInfo], attention: [AttentionSegment], agentRuns: [AgentRun], clock: [ClockSegment],
    lines: [ReportLine], unassigned: [UnassignedDay], places: [PlaceDay], windows: [WindowStretch],
    sharedSessions: [SharedSession], now: NowState
  ) {
    self.sessions = sessions
    self.attention = attention
    self.agentRuns = agentRuns
    self.clock = clock
    self.lines = lines
    self.unassigned = unassigned
    self.places = places
    self.windows = windows
    self.sharedSessions = sharedSessions
    self.now = now
  }
}
