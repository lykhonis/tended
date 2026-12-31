import TrackerCore

/// The rules said one by one for a single moment, by looking through everything that was recorded.
struct SlotCount {
  struct Result: Equatable {
    let reason: AttentionReason
    let kind: AttentionKind
    let session: String?
    let target: Target
    let basis: Basis
  }

  private struct Signal {
    let session: String?
    let order: (Int64, String)
  }

  private struct LastAttention {
    let session: String?
    let target: Target
    let end: Int64
  }

  private let day: AttentionDay
  private let known: [Observation]
  private let inputs: [Int64]

  init(_ day: AttentionDay) {
    self.day = day
    known = day.observations.filter { $0.at <= day.now }.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    inputs = known.compactMap { observation in
      guard case .inputMinute(let at) = observation.data, at <= day.now else { return nil }
      return at
    }.sorted()
  }

  func results() -> [Int64: Result] {
    var results: [Int64: Result] = [:]
    var last: LastAttention?
    let end = min(day.now, RandomAttention.whole.end)
    for moment in stride(from: RandomAttention.whole.start, to: end, by: Int(RandomAttention.slot)) {
      let result = result(at: moment, last)
      results[moment] = result
      guard let result, [.pin, .sessionInFront, .estimated].contains(result.reason) else { continue }
      let end = result.reason == .estimated ? lastAction(at: moment)?.at : moment + RandomAttention.slot
      last = LastAttention(session: result.session, target: result.target, end: end ?? moment)
    }
    return results
  }

  private func result(at moment: Int64, _ last: LastAttention?) -> Result? {
    let isRunning = day.coverage.contains { $0.start <= moment && moment < $0.end }
    let basis = isRunning ? Basis.observed : .estimated
    let front = isRunning ? sessionInFront(at: moment) : estimatedSession(at: moment)
    let decision = front.map { day.targets.decision(sessionID: $0, at: moment) }
    var ofTurn: Correction?
    if case .correction(let id, _) = decision?.source { ofTurn = day.corrections.first { $0.id == id } }
    let ofMoment = day.corrections.filter { correction in
      guard correction.revertedAt == nil, correction.sessionID == nil, let start = correction.startAt,
        let end = correction.endAt
      else { return false }
      return start <= moment && moment < end
    }
    .max { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }

    // 1
    if let ofMoment, ofTurn.map({ ($0.createdAt, $0.id) <= (ofMoment.createdAt, ofMoment.id) }) ?? true {
      guard let clientID = ofMoment.clientID else { return nil }
      return Result(
        reason: .correction, kind: .active, session: nil,
        target: .client(clientID: clientID, projectID: ofMoment.projectID), basis: basis)
    }
    // 2
    if isLocked(at: moment) || isAsleep(at: moment) { return nil }
    guard isRunning else {
      guard let front, let decision, let action = lastAction(at: moment) else { return nil }
      let isWait = waited(for: action).map { $0.start <= moment && moment < $0.end } ?? false
      return Result(
        reason: .estimated, kind: isWait ? .attendedWait : .active, session: front, target: decision.target,
        basis: basis)
    }
    // 3
    if ofTurn == nil, let target = pinned(at: moment) {
      return Result(reason: .pin, kind: .active, session: nil, target: target, basis: basis)
    }
    // 4
    let input = inputs.last { $0 <= moment }
    let isPresent = isPresent(at: moment)
    if isPresent, let front, let decision {
      return Result(reason: .sessionInFront, kind: .active, session: front, target: decision.target, basis: basis)
    }
    // 5
    if !isPresent, let last, isOnSession(ofTheClientOf: last.target, last.session, at: moment),
      isRunFor(last, at: moment), moment < last.end + waitLimit(last.target, at: last.end)
    {
      return Result(
        reason: .attendedWait, kind: .attendedWait, session: last.session, target: last.target, basis: basis)
    }
    // 6
    if !isPresent, let input, let front, let decision {
      let settings = settings(at: input)
      let isRead = known.contains { response in
        guard case .responseFinished(let tokens) = response.data, response.sessionID == front, response.at > input,
          response.at <= moment
        else { return false }
        let allowance = min(tokens * settings.readingSecondsPer1000Tokens / 1000, settings.readingLimitSeconds)
        return moment < input + Int64(allowance) * 1000
      }
      if isRead {
        return Result(reason: .reading, kind: .active, session: front, target: decision.target, basis: basis)
      }
    }
    // 7
    if isPresent {
      return Result(reason: .elsewhere, kind: .elsewhere, session: nil, target: .unassigned, basis: basis)
    }
    return nil
  }

  // MARK: What was recorded

  private func settings(at moment: Int64) -> GlobalSettings {
    day.config.settings.value(on: day.zones.day(at: moment))
  }

  private func waitLimit(_ target: Target, at moment: Int64) -> Int64 {
    let settings = settings(at: moment)
    guard case .client(let clientID, _) = target else { return Int64(settings.attendedWaitLimitSeconds) * 1000 }
    let terms = day.config.terms.value(clientID: clientID, on: day.zones.day(at: moment), settings: settings)
    return Int64(terms.attendedWaitLimitSeconds) * 1000
  }

  private func latest(at moment: Int64, _ kinds: Set<ObservationKind>) -> Observation? {
    known.last { $0.at <= moment && kinds.contains($0.data.kind) }
  }

  func isPresent(at moment: Int64) -> Bool {
    guard let input = inputs.last(where: { $0 <= moment }) else { return false }
    let next = inputs.first { $0 > moment } ?? day.now
    return next - input <= Int64(settings(at: input).idleAfterSeconds) * 1000
  }

  private func endOfApp(at moment: Int64) -> Int64? {
    day.coverage.filter { $0.start <= moment && moment < $0.end }.map(\.end).min()
  }

  private func isLocked(at moment: Int64) -> Bool {
    let changes = known.filter { $0.data == .screenLocked || $0.data == .screenUnlocked }
    return changes.enumerated().contains { index, lock in
      guard lock.data == .screenLocked, lock.at <= moment else { return false }
      let later = changes[(index + 1)...]
      if later.first?.data == .screenUnlocked { return moment < later.first?.at ?? .max }
      let isUnlocked = later.contains { $0.data == .screenUnlocked && $0.at <= moment }
      return !isUnlocked && endOfApp(at: lock.at).map { moment < $0 } ?? false
    }
  }

  private func isAsleep(at moment: Int64) -> Bool {
    known.enumerated().contains { index, slept in
      guard slept.data == .systemSlept, slept.at <= moment else { return false }
      let later = known[(index + 1)...].filter { $0.source == .presence }
      let change = later.first { $0.data == .systemWoke || $0.data == .systemSlept }
      return moment < (change?.data == .systemWoke ? change : later.first)?.at ?? .max
    }
  }

  private func pinned(at moment: Int64) -> Target? {
    let change = latest(at: moment, [.pinStarted, .pinEnded, .screenLocked, .systemSlept])
    guard let change, case .pinStarted(let clientID, let projectID) = change.data,
      let end = endOfApp(at: change.at), moment < end
    else { return nil }
    return .client(clientID: clientID, projectID: projectID)
  }

  // MARK: The session in front

  private func isAction(_ observation: Observation) -> Bool {
    let isTopLevel = day.sessions.contains { $0.id == observation.sessionID && $0.parentID == nil }
    return switch observation.data {
    case .promptSent(_, let automation): isTopLevel && !automation
    case .ownerAnswered, .resultViewed: observation.sessionID != nil
    default: false
    }
  }

  private func lastAction(at moment: Int64) -> Observation? {
    known.last { $0.at <= moment && isAction($0) }
  }

  private func estimatedSession(at moment: Int64) -> String? {
    lastAction(at: moment).flatMap { moment < end(of: $0) ? $0.sessionID : nil }
  }

  private func sessionInFront(at moment: Int64) -> String? {
    let statements = ["win-1", "win-2", "win-3"].compactMap { window in
      known.last { $0.at <= moment && $0.window == window }
    }
    let focused = statements.filter { $0.isFocused && moment < $0.at + 150_000 }
    let unfocused = statements.filter { !$0.isFocused }
    let actions = known.filter { action in
      action.at <= moment && isAction(action) && moment < end(of: action)
        && unfocused.allSatisfy { ($0.at, $0.id) < (action.at, action.id) }
    }
    return (focused + actions).max { ($0.at, $0.id) < ($1.at, $1.id) }?.sessionID
  }

  /// What counts of the run that goes on at the action or that a prompt starts, moment by moment.
  private func waited(for action: Observation) -> TimeRange? {
    guard let session = action.sessionID else { return nil }
    let slot = RandomAttention.slot
    let idle = Int64(settings(at: action.at).idleAfterSeconds) * 1000
    let isRunning = { moment in
      day.runs.contains {
        $0.sessionID == session && !$0.automation && $0.range.start <= moment && moment < $0.range.end
      }
    }
    var start = action.at
    if action.data.kind == .promptSent {
      while !isRunning(start), start < action.at + idle { start += slot }
    }
    guard isRunning(start), start < action.at + idle else { return nil }
    let target = day.targets.decision(sessionID: session, at: action.at).target
    let limit = action.at + waitLimit(target, at: action.at)
    var end = start
    while isRunning(end), end < limit { end += slot }
    return start < end ? TimeRange(start: start, end: end) : nil
  }

  private func end(of action: Observation) -> Int64 {
    (waited(for: action)?.end ?? action.at) + Int64(settings(at: action.at).idleAfterSeconds) * 1000
  }

  func isOnSession(ofTheClientOf target: Target, _ session: String?, at moment: Int64) -> Bool {
    guard let front = sessionInFront(at: moment) else { return false }
    let shown = day.targets.decision(sessionID: front, at: moment).target
    return isSameClientOrFamily((target, session), (shown, front))
  }

  private func isRunFor(_ last: LastAttention, at moment: Int64) -> Bool {
    day.runs.contains { run in
      !run.automation && run.range.start <= moment && moment < run.range.end
        && isSameClientOrFamily((last.target, last.session), (run.target, run.sessionID))
    }
  }

  private func isSameClientOrFamily(
    _ one: (target: Target, session: String?), _ other: (target: Target, session: String?)
  ) -> Bool {
    switch (one.target, other.target) {
    case (.client(let one, _), .client(let other, _)): one == other
    case (.client, _), (_, .client): false
    default: family(one.session) == family(other.session)
    }
  }

  private func family(_ session: String?) -> String? { day.sessions.first { $0.id == session }?.topLevelID }
}

extension Observation {
  fileprivate var window: String? {
    switch data {
    case .viewChanged(let window, _), .viewAlive(let window), .viewClosed(let window): window
    default: nil
    }
  }

  fileprivate var isFocused: Bool {
    switch data {
    case .viewChanged(_, .focused), .viewAlive: true
    default: false
    }
  }
}
