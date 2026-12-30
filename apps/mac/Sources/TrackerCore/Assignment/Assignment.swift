/// The one place that decides which client a turn, and the agent time it starts, belongs to.
public enum Assignment {
  public static func resolve(
    observations: [Observation], sessions: [SessionInfo], config: ConfigHistory, corrections: [Correction],
    coverage: [TimeRange], zones: ZoneHistory
  ) -> TargetMap {
    let order = TargetOrder(
      corrections: TurnCorrections(corrections, sessions: sessions),
      pins: PinHistory(observations: observations, coverage: coverage),
      config: config,
      zones: zones)
    let prompts = Dictionary(grouping: observations.filter { $0.data.kind == .promptSent }.inOrder(), by: \.sessionID)
    let families = Dictionary(grouping: sessions, by: \.topLevelID)
    let turns = families.compactMapValues { family -> [TargetMap.DecidedTurn]? in
      // A top-level session that was never seen itself starts with the first of its subagents.
      let topLevel = family.first { $0.id == $0.topLevelID }
      guard let first = topLevel ?? family.min(by: { $0.firstSeenAt < $1.firstSeenAt }) else { return nil }
      return Turn.all(firstSeenAt: first.firstSeenAt, prompts: prompts[first.topLevelID] ?? []).map { turn in
        let folder = topLevel?.folder(at: turn.start)
        return TargetMap.DecidedTurn(
          start: turn.start, decision: order.decision(turn, topLevelID: first.topLevelID, folder: folder),
          folder: folder)
      }
    }
    let subagents = sessions.filter { $0.id != $0.topLevelID }.map { ($0.id, $0) }
    return TargetMap(turns: turns, subagents: Dictionary(subagents, uniquingKeysWith: { $1 }))
  }
}

/// The order in which the client of a turn is decided. The first step that gives an answer decides.
private struct TargetOrder {
  let corrections: TurnCorrections
  let pins: PinHistory
  let config: ConfigHistory
  let zones: ZoneHistory

  /// `folder` is the folder of the top-level session at the start of the turn, nil when none is known.
  func decision(_ turn: Turn, topLevelID: String, folder: String?) -> TargetDecision {
    let (target, source) =
      corrected(turn, topLevelID) ?? pinned(turn) ?? ruled(turn, folder) ?? (.unassigned, TargetSource.none)
    return TargetDecision(target: target, automation: turn.opener == .automation, source: source)
  }

  private func corrected(_ turn: Turn, _ topLevelID: String) -> (Target, TargetSource)? {
    guard let correction = corrections.deciding(turn, topLevelID: topLevelID), let target = correction.target else {
      return nil
    }
    return (target, .correction(id: correction.id, createdAt: correction.createdAt))
  }

  private func pinned(_ turn: Turn) -> (Target, TargetSource)? {
    guard turn.opener == .owner, let pin = pins.pin(at: turn.start) else { return nil }
    return (pin.target, .pin(observationID: pin.observationID))
  }

  private func ruled(_ turn: Turn, _ folder: String?) -> (Target, TargetSource)? {
    guard let folder, let rule = config.rule(folder: folder, on: zones.day(at: turn.start))
    else { return nil }
    return (rule.target, .folderRule(path: rule.path))
  }
}
