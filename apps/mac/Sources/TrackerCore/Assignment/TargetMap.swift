/// The decision for every turn, made only by `Assignment.resolve`.
public struct TargetMap: Sendable {
  struct DecidedTurn {
    let start: Int64
    let decision: TargetDecision
  }

  /// By top-level session, in order.
  private let turns: [String: [DecidedTurn]]
  private let subagents: [String: SessionInfo]

  init(turns: [String: [DecidedTurn]], subagents: [String: SessionInfo]) {
    self.turns = turns
    self.subagents = subagents
  }

  /// Top-level session: the decision for the turn that contains the moment.
  /// Subagent session: that of its top-level session's turn in which it was first seen, for every moment.
  public func decision(sessionID: String, at moment: Int64) -> TargetDecision {
    if let subagent = subagents[sessionID] {
      return decision(topLevelID: subagent.topLevelID, at: subagent.firstSeenAt)
    }
    return decision(topLevelID: sessionID, at: moment)
  }

  /// The moments at which a turn starts, in order, each once; none for a subagent session.
  public func turnBoundaries(topLevelID: String) -> [Int64] {
    Set(turns[topLevelID]?.map(\.start) ?? []).sorted()
  }

  private func decision(topLevelID: String, at moment: Int64) -> TargetDecision {
    let turns = turns[topLevelID] ?? []
    return (turns.last(atOrBefore: moment, by: \.start) ?? turns.first)?.decision
      ?? TargetDecision(target: .unassigned, automation: false, source: .none)
  }
}
