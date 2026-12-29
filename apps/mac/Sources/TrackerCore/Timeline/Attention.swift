/// Whether the app was running and recorded the owner's presence.
public enum Basis: Sendable, Equatable, Codable {
  case observed, estimated
}

public enum AttentionKind: Sendable, Equatable, Codable {
  case active, attendedWait, elsewhere
}

/// The rule that gave a stretch of attention.
public enum AttentionReason: String, Sendable, Codable {
  /// A correction with a time range and no session.
  case correction
  case pin
  /// Present with a session in front.
  case sessionInFront
  case attendedWait
  case reading
  /// Present with no session in front.
  case elsewhere
  /// After an owner action, where the app was not running.
  case estimated
}

/// A stretch in which the same facts say what the owner was on.
public struct AttentionSegment: Sendable, Equatable, Codable {
  public let range: TimeRange
  public let kind: AttentionKind
  /// nil where a pin, a correction of a time range or no session at all decided.
  public let sessionID: String?
  public let target: Target
  public let basis: Basis
  public let reason: AttentionReason
  /// The observations and corrections it came from, none of which is later than its start.
  public let evidence: [String]

  public init(
    range: TimeRange, kind: AttentionKind, sessionID: String?, target: Target, basis: Basis, reason: AttentionReason,
    evidence: [String]
  ) {
    self.range = range
    self.kind = kind
    self.sessionID = sessionID
    self.target = target
    self.basis = basis
    self.reason = reason
    self.evidence = evidence
  }
}

extension Timeline {
  /// What the owner was on, in order and without overlaps, up to `now`. `agentRuns` are those of all that is loaded,
  /// not only of the range, because an action before the range can have started one.
  public static func attention(
    observations: [Observation], coverage: [TimeRange], agentRuns: [AgentRun], corrections: [Correction],
    targets: TargetMap, settings: SettingsHistory, terms: TermsHistory, zones: ZoneHistory, range: TimeRange,
    now: Int64
  ) -> [AttentionSegment] {
    let past = observations.filter { $0.at <= now }.inOrder()
    let limits = AttentionLimits(settings: settings, terms: terms, zones: zones)
    let sessions = Facts.sessions(observations: observations)
    let topLevelIDs = Dictionary(sessions.map { ($0.id, $0.topLevelID) }, uniquingKeysWith: { $1 })
    let runs = CountedRuns(agentRuns, observations: observations, topLevelIDs: topLevelIDs)
    let actions = past.enumerated().compactMap { order, observation -> OwnerAction? in
      guard let sessionID = observation.sessionID,
        observation.isOwnerAction(inTopLevelSession: topLevelIDs[sessionID] == sessionID)
      else { return nil }
      return OwnerAction(
        observation, order: Int64(order), sessionID: sessionID, runs: runs, limits: limits,
        target: targets.decision(sessionID: sessionID, at: observation.at).target)
    }
    let rules = AttentionRules(
      coverage: Stretches(coverage),
      corrections: Stretches(ofTimeRanges: corrections),
      correctionsByID: Dictionary(corrections.map { ($0.id, $0) }, uniquingKeysWith: { $1 }),
      pauses: Stretches(PauseHistory(observations: past).ranges(in: TimeRange(start: .min, end: .max))),
      absences: Stretches(Absence.ranges(in: past, coverage: coverage)),
      pins: PinHistory(observations: past, coverage: coverage),
      inputs: InputMoment.all(in: past, now: now, idleLimit: limits.idle),
      inFront: Stretches(inFront: past, actions: actions),
      estimates: Stretches(estimatesAfter: actions),
      runs: runs,
      responses: Response.bySession(in: past),
      targets: targets,
      limits: limits)

    // Every fact can change what holds, and the ends of the app's running times end its pins.
    let changes = past.map(\.at) + coverage.flatMap { [$0.start, $0.end] }
    var days = LocalDays(zones: zones)
    return rules.segments(changingAt: changes, until: min(now, range.end)).flatMap { segment -> [AttentionSegment] in
      guard let visible = segment.range.intersection(range) else { return [] }
      return days.split(visible).map { segment.with(range: $0) }
    }
  }
}

/// The one place that decides what the owner was on.
private struct AttentionRules {
  /// What is known of a moment, before any rule.
  struct Scene {
    let moment: Int64
    let isAppRunning: Bool
    let front: InFront?
    let decision: TargetDecision?
    /// The correction that decided the client of the turn in front.
    let turnCorrection: Correction?
    let input: InputMoment?
    let last: LastAttention?

    var isPresent: Bool { input?.isPresent ?? false }
    var basis: Basis { isAppRunning ? .observed : .estimated }
  }

  enum Outcome {
    case nothing
    /// Holds until its end at most.
    case attention(AttentionSegment)
  }

  /// What the owner was on last, for the wait after it. Reading and waiting do not count, so neither makes a wait
  /// longer. Neither does a correction of a time range: it gives a client the time, and is no sign of the owner.
  struct LastAttention {
    let segment: AttentionSegment
    /// The end; for an estimate its action, because nothing after that is known.
    let end: Int64
  }

  let coverage: Stretches<Void>
  let corrections: Stretches<Correction>
  let correctionsByID: [String: Correction]
  let pauses: Stretches<Void>
  let absences: Stretches<Void>
  let pins: PinHistory
  let inputs: Stretches<InputMoment>
  let inFront: Stretches<InFront>
  let estimates: Stretches<Estimate>
  let runs: CountedRuns
  let responses: [String: [Response]]
  let targets: TargetMap
  let limits: AttentionLimits

  /// The first rule that applies decides.
  private func outcome(_ scene: Scene) -> Outcome {
    guard scene.isAppRunning else {
      return corrected(scene) ?? paused(scene) ?? away(scene) ?? estimated(scene) ?? .nothing
    }
    return corrected(scene)  // 1
      ?? paused(scene) ?? away(scene)  // 2
      ?? pinned(scene)  // 3
      ?? onSession(scene)  // 4
      ?? waiting(scene)  // 5
      ?? reading(scene)  // 6
      ?? elsewhere(scene)  // 7
      ?? .nothing  // 8
  }

  /// `changes` are the moments at which something was recorded, or the app started or stopped.
  func segments(changingAt changes: [Int64], until end: Int64) -> [AttentionSegment] {
    let edges = [
      changes, corrections.edges, pauses.edges, absences.edges, inputs.edges, inFront.edges, estimates.edges,
      runs.edges,
    ].joined()
    let moments = Set(edges.filter { $0 < end }).sorted()
    var segments: [AttentionSegment] = []
    var last: LastAttention?
    for (start, next) in zip(moments, moments.dropFirst() + [end]) {
      var moment = start
      while moment < next {
        let scene = scene(at: moment, last: last)
        guard case .attention(let decided) = outcome(scene) else { break }
        let segment = decided.with(range: TimeRange(start: moment, end: min(next, decided.range.end)))
        last = lastAttention(after: segment, scene) ?? last
        segments.appendJoining(segment)
        moment = segment.range.end
      }
    }
    return segments
  }

  private func scene(at moment: Int64, last: LastAttention?) -> Scene {
    let isAppRunning = coverage.contains(moment)
    let front = isAppRunning ? inFront.value(at: moment) : estimates.value(at: moment)?.inFront
    let decision = front?.sessionID.map { targets.decision(sessionID: $0, at: moment) }
    return Scene(
      moment: moment, isAppRunning: isAppRunning, front: front, decision: decision,
      turnCorrection: decision?.source.correctionID.flatMap { correctionsByID[$0] }, input: inputs.value(at: moment),
      last: last)
  }

  private func lastAttention(after segment: AttentionSegment, _ scene: Scene) -> LastAttention? {
    switch segment.reason {
    case .pin, .sessionInFront: LastAttention(segment: segment, end: segment.range.end)
    case .estimated: estimates.value(at: scene.moment).map { LastAttention(segment: segment, end: $0.actionAt) }
    case .correction, .attendedWait, .reading, .elsewhere: nil
    }
  }

  private func attention(
    _ scene: Scene, _ reason: AttentionReason, kind: AttentionKind = .active, sessionID: String? = nil,
    target: Target, evidence: [String], until: Int64 = .max
  ) -> Outcome {
    .attention(
      AttentionSegment(
        range: TimeRange(start: scene.moment, end: until), kind: kind, sessionID: sessionID, target: target,
        basis: scene.basis, reason: reason, evidence: evidence.withoutRepeats))
  }

  /// A time range decides, unless the correction of the turn in front was created after it.
  private func corrected(_ scene: Scene) -> Outcome? {
    guard let correction = corrections.value(at: scene.moment), let target = correction.target else { return nil }
    if let turnCorrection = scene.turnCorrection, correction.isCreatedBefore(turnCorrection) { return nil }
    switch correction.kind {
    case .assign: return attention(scene, .correction, target: target, evidence: [correction.id])
    case .exclude: return .nothing
    }
  }

  private func paused(_ scene: Scene) -> Outcome? {
    pauses.contains(scene.moment) ? .nothing : nil
  }

  private func away(_ scene: Scene) -> Outcome? {
    absences.contains(scene.moment) ? .nothing : nil
  }

  /// A corrected turn ranks above the pin.
  private func pinned(_ scene: Scene) -> Outcome? {
    guard scene.turnCorrection == nil, let pin = pins.pin(at: scene.moment) else { return nil }
    return attention(scene, .pin, target: pin.target, evidence: [pin.observationID])
  }

  private func onSession(_ scene: Scene) -> Outcome? {
    guard scene.isPresent, let input = scene.input, let front = scene.front, let decision = scene.decision else {
      return nil
    }
    return attention(
      scene, .sessionInFront, sessionID: front.sessionID, target: decision.target,
      evidence: [input.observationID] + front.evidence + decision.source.evidence)
  }

  private func waiting(_ scene: Scene) -> Outcome? {
    guard let last = scene.last, let run = runs.waitedFor(after: last.segment, at: scene.moment) else { return nil }
    let until = last.end + limits.wait(for: last.segment.target, at: last.end)
    guard scene.moment < until else { return nil }
    // The input at which the attention ended, when it ended because no other followed.
    let lastInput = scene.input.flatMap { $0.at == last.end ? $0.observationID : nil }
    return attention(
      scene, .attendedWait, kind: .attendedWait, sessionID: last.segment.sessionID, target: last.segment.target,
      evidence: last.segment.evidence + [lastInput].compactMap(\.self) + run, until: until)
  }

  private func reading(_ scene: Scene) -> Outcome? {
    guard let input = scene.input, !input.isPresent, let front = scene.front, let sessionID = front.sessionID,
      let decision = scene.decision, scene.moment < input.at + limits.longestReading(at: input.at),
      let response = Response.longest(in: responses[sessionID] ?? [], after: input.at, until: scene.moment)
    else { return nil }
    let until = input.at + limits.reading(tokens: response.tokens, at: input.at)
    guard scene.moment < until else { return nil }
    return attention(
      scene, .reading, sessionID: sessionID, target: decision.target,
      evidence: [input.observationID, response.observationID] + front.evidence + decision.source.evidence,
      until: until)
  }

  private func elsewhere(_ scene: Scene) -> Outcome? {
    guard scene.isPresent, let input = scene.input else { return nil }
    return attention(scene, .elsewhere, kind: .elsewhere, target: .unassigned, evidence: [input.observationID])
  }

  private func estimated(_ scene: Scene) -> Outcome? {
    guard let estimate = estimates.value(at: scene.moment), let decision = scene.decision else { return nil }
    return attention(
      scene, .estimated, kind: estimate.kind, sessionID: estimate.inFront.sessionID, target: decision.target,
      evidence: estimate.inFront.evidence + decision.source.evidence)
  }
}

/// Cuts ranges, given in order, at local midnight.
private struct LocalDays {
  let zones: ZoneHistory
  private var current: TimeRange?

  init(zones: ZoneHistory) {
    self.zones = zones
  }

  mutating func split(_ range: TimeRange) -> [TimeRange] {
    var parts: [TimeRange] = []
    var start = range.start
    while start < range.end {
      if current?.contains(start) != true {
        current = zones.range(of: zones.day(at: start)).first { $0.contains(start) }
      }
      let end = min(current?.end ?? range.end, range.end)
      parts.append(TimeRange(start: start, end: end))
      start = end
    }
    return parts
  }
}

extension Stretches<Correction> {
  /// Those of a time range and no session. Where several apply, the one created last counts.
  fileprivate init(ofTimeRanges corrections: [Correction]) {
    self.init(
      corrections.counted.compactMap { correction in correction.rangeOfAnySession.map { ($0, correction) } })
  }
}

private struct Response {
  let at: Int64
  let observationID: String
  let tokens: Int

  static func bySession(in past: [Observation]) -> [String: [Response]] {
    past.reduce(into: [:]) { responses, observation in
      guard case .responseFinished(let tokens) = observation.data, let sessionID = observation.sessionID else {
        return
      }
      responses[sessionID, default: []].append(
        Response(at: observation.at, observationID: observation.id, tokens: tokens))
    }
  }

  /// The one with the most tokens that finished after the input, and the first of several.
  static func longest(in responses: [Response], after input: Int64, until moment: Int64) -> Response? {
    responses.reversed().drop { $0.at > moment }.prefix { $0.at > input }.reversed()
      .reduce(nil) { longest, response in
        longest.map { $0.tokens >= response.tokens } ?? false ? longest : response
      }
  }
}

extension AttentionSegment {
  fileprivate func with(range: TimeRange) -> AttentionSegment {
    AttentionSegment(
      range: range, kind: kind, sessionID: sessionID, target: target, basis: basis, reason: reason,
      evidence: evidence)
  }
}

extension [AttentionSegment] {
  /// Makes one segment of two that touch and say the same on the same evidence.
  fileprivate mutating func appendJoining(_ segment: AttentionSegment) {
    if let last, last.range.end == segment.range.start, last.with(range: segment.range) == segment {
      self[count - 1] = segment.with(range: TimeRange(start: last.range.start, end: segment.range.end))
    } else {
      append(segment)
    }
  }
}

extension TargetSource {
  fileprivate var correctionID: String? {
    if case .correction(let id, _) = self { id } else { nil }
  }
}

extension [String] {
  fileprivate var withoutRepeats: [String] {
    reduce(into: []) { kept, id in
      if !kept.contains(id) { kept.append(id) }
    }
  }
}
