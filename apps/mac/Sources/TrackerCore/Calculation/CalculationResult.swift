/// What a calculation gives for its range.
public struct CalculationResult: Sendable, Equatable, Codable {
  /// Those with attention or agent time in the range, and their top-level sessions.
  public let sessions: [SessionInfo]
  public let attention: [AttentionSegment]
  public let agentRuns: [AgentRun]
  public let clock: [ClockSegment]
  public let lines: [ReportLine]
  public let unassigned: UnassignedTime
  /// At `now` of the input, also when that is outside the range.
  public let now: NowState

  public init(
    sessions: [SessionInfo], attention: [AttentionSegment], agentRuns: [AgentRun], clock: [ClockSegment],
    lines: [ReportLine], unassigned: UnassignedTime, now: NowState
  ) {
    self.sessions = sessions
    self.attention = attention
    self.agentRuns = agentRuns
    self.clock = clock
    self.lines = lines
    self.unassigned = unassigned
    self.now = now
  }
}
