/// The decision for every turn, made only by `Assignment.resolve`.
public struct TargetMap: Sendable {
  struct DecidedTurn {
    let start: Int64
    let decision: TargetDecision
    /// The folder of the top-level session at the start of the turn; nil when none is known.
    let folder: String?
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
    turn(sessionID: sessionID, at: moment)?.decision
      ?? TargetDecision(target: .unassigned, automation: false, source: .none)
  }

  /// The folder of the turn that `decision` gives. Nil when there is no turn, when the top-level session was never seen
  /// itself, and when no folder of it is known.
  func folder(sessionID: String, at moment: Int64) -> String? {
    turn(sessionID: sessionID, at: moment)?.folder
  }

  /// The moments at which a turn starts, in order, each once; none for a subagent session.
  public func turnBoundaries(topLevelID: String) -> [Int64] {
    Set(turns[topLevelID]?.map(\.start) ?? []).sorted()
  }

  private func turn(sessionID: String, at moment: Int64) -> DecidedTurn? {
    if let subagent = subagents[sessionID] {
      return turn(topLevelID: subagent.topLevelID, at: subagent.firstSeenAt)
    }
    return turn(topLevelID: sessionID, at: moment)
  }

  private func turn(topLevelID: String, at moment: Int64) -> DecidedTurn? {
    let turns = turns[topLevelID] ?? []
    return turns.last(atOrBefore: moment, by: \.start) ?? turns.first
  }
}
