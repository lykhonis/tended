/// An owner prompt, an answer or a look at a result, with its span: until the idle limit after the run in progress
/// ends, with the run counted for at most the wait limit, and without a run until the idle limit after the action.
struct OwnerAction {
  let observation: Observation
  /// Its place among all observations.
  let order: Int64
  let sessionID: String
  /// The part of the run that counts.
  let run: CountedRuns.Stretch?
  /// While the action alone keeps the session in front.
  let alone: TimeRange
  let span: TimeRange

  /// A run starts some milliseconds after its prompt, so for a prompt the run in progress is also one that starts
  /// while the prompt alone still counts. An answer or a look starts none.
  init(
    _ observation: Observation, order: Int64, sessionID: String, runs: CountedRuns, limits: AttentionLimits,
    target: Target
  ) {
    let start = observation.at
    let idle = limits.idle(at: start)
    let latestStart = observation.data.kind == .promptSent ? start + idle : start
    let counted = TimeRange(start: start, end: start + limits.wait(for: target, at: start))
    let run = runs.run(sessionID: sessionID, at: start, orStartingBefore: latestStart).flatMap { run in
      run.range.intersection(counted).map { CountedRuns.Stretch(range: $0, evidence: run.evidence) }
    }
    self.observation = observation
    self.order = order
    self.sessionID = sessionID
    self.run = run
    alone = TimeRange(start: start, end: start + idle)
    span = TimeRange(start: start, end: (run?.range.end ?? start) + idle)
  }

  var evidence: [String] { [observation.id] }
  var evidenceWithRun: [String] { evidence + (run?.evidence ?? []) }
}

/// What an owner action tells where the app was not running.
struct Estimate {
  let actionAt: Int64
  let kind: AttentionKind
  let inFront: InFront
}

extension Stretches<Estimate> {
  /// Until the next action or the end of the span: a wait during the run, and active otherwise. The actions are in
  /// order.
  init(estimatesAfter actions: [OwnerAction]) {
    let layers = zip(actions, actions.dropFirst().map(\.observation.at) + [.max]).flatMap { action, next in
      let run = action.run?.range ?? TimeRange(start: action.span.end, end: action.span.end)
      let parts: [(TimeRange, AttentionKind, [String])] = [
        (TimeRange(start: action.span.start, end: run.start), .active, action.evidence),
        (run, .attendedWait, action.evidenceWithRun),
        (TimeRange(start: run.end, end: action.span.end), .active, action.evidenceWithRun),
      ]
      return parts.compactMap { range, kind, evidence in
        range.intersection(TimeRange(start: action.span.start, end: next)).map { range in
          (
            range,
            Estimate(
              actionAt: action.observation.at, kind: kind,
              inFront: InFront(sessionID: action.sessionID, evidence: evidence))
          )
        }
      }
    }
    self.init(layers)
  }
}
