import Foundation

/// The one place that decides what is on a client's clock and in which category.
///
/// It works on exact stretches in milliseconds, not on clock minutes, so nothing is lost or counted twice where a run
/// or an input lies within a minute.
public enum BillableClock {
  /// In order. The clocks of two clients are independent and can overlap; that of one client never overlaps itself.
  public static func build(
    attention: [AttentionSegment], agentRuns: [AgentRun], settings: SettingsHistory, terms: TermsHistory,
    zones: ZoneHistory
  ) -> [ClockSegment] {
    var days = LocalDayLookup(zones: zones)
    var terms = TermsLookup(settings: settings, terms: terms)
    var billed: [String: [(range: TimeRange, value: Claim)]] = [:]
    for claim in attention.compactMap(Claim.init) + agentRuns.compactMap(Claim.init) {
      for part in days.split(claim.range)
      where claim.isBilled(under: terms.terms(clientID: claim.clientID, on: part.day)) {
        billed[claim.clientID, default: []].append((part.range, claim))
      }
    }
    return billed.flatMap { clientID, claims in
      Overlaps(claims).stretches.reduce(into: [ClockSegment]()) { segments, stretch in
        let segment = ClockSegment(range: stretch.range, clientID: clientID, claims: stretch.values)
        segments.appendJoining(segment, isStartOfDay: days.starts.contains(segment.range.start))
      }
    }
    .inOrder()
  }
}

/// What puts a stretch on a client's clock.
private struct Claim {
  let range: TimeRange
  let clientID: String
  let projectID: String?
  let category: ClockCategory
  let basis: Basis
  let sessionID: String?
  let evidence: [String]

  init?(_ segment: AttentionSegment) {
    guard case .client(let clientID, let projectID) = segment.target else { return nil }
    switch segment.kind {
    case .active: category = .attention
    case .attendedWait: category = .attendedWait
    case .elsewhere: return nil
    }
    range = segment.range
    self.clientID = clientID
    self.projectID = projectID
    basis = segment.basis
    sessionID = segment.sessionID
    evidence = segment.evidence
  }

  init?(_ run: AgentRun) {
    guard !run.automation, case .client(let clientID, let projectID) = run.target else { return nil }
    category = .agent
    range = run.range
    self.clientID = clientID
    self.projectID = projectID
    basis = .observed
    sessionID = run.sessionID
    evidence = run.evidence
  }

  func isBilled(under terms: ResolvedTerms) -> Bool {
    switch category {
    case .attention: true
    case .attendedWait: terms.attendedWaitBilled
    case .agent: terms.agentBilled
    }
  }
}

extension ClockCategory {
  /// Of those that apply to a moment, the first counts.
  fileprivate static let byRank: [ClockCategory] = [.attention, .attendedWait, .agent]
}

extension ClockSegment {
  /// `claims` are all that apply, at least one.
  fileprivate init(range: TimeRange, clientID: String, claims: [Claim]) {
    let category = ClockCategory.byRank.first { rank in claims.contains { $0.category == rank } } ?? .agent
    // The order does not depend on the starts, because those change with the part of the days that is asked for.
    let counted = claims.filter { $0.category == category }.sorted { ($0.sessionID ?? "") < ($1.sessionID ?? "") }
    var named: Set<String> = []
    self.init(
      range: range, clientID: clientID, category: category,
      projectShares: ProjectShare.equal(among: counted),
      basis: counted.contains { $0.basis == .estimated } ? .estimated : .observed,
      evidence: counted.flatMap(\.evidence).filter { named.insert($0).inserted })
  }

  func with(range: TimeRange, basis: Basis? = nil) -> ClockSegment {
    ClockSegment(
      range: range, clientID: clientID, category: category, projectShares: projectShares, basis: basis ?? self.basis,
      evidence: evidence)
  }
}

extension ProjectShare {
  /// In the order of the projects. The last one takes what the division leaves, so that together they are exactly 1.
  fileprivate static func equal(among claims: [Claim]) -> [ProjectShare] {
    let byProject = Dictionary(grouping: claims, by: \.projectID)
    let ordered = byProject.sorted { String?.isOrderedBefore($0.key, $1.key) }
    let share = 1 / Decimal(ordered.count)
    let last = 1 - share * Decimal(ordered.count - 1)
    return ordered.enumerated().map { place, project in
      ProjectShare(
        projectID: project.key, share: place == ordered.count - 1 ? last : share,
        sessionIDs: Set(project.value.compactMap(\.sessionID)).sorted())
    }
  }
}

extension [ClockSegment] {
  /// Makes one segment of two that touch and say the same, except at the start of a day.
  fileprivate mutating func appendJoining(_ segment: ClockSegment, isStartOfDay: Bool) {
    if let last, last.range.end == segment.range.start, !isStartOfDay,
      last.with(range: segment.range) == segment
    {
      self[count - 1] = segment.with(range: TimeRange(start: last.range.start, end: segment.range.end))
    } else {
      append(segment)
    }
  }

  /// Marks the agent time outside the app's running times, where no presence was recorded, as attention is marked there.
  func estimatingAgentTime(outside coverage: [TimeRange]) -> [ClockSegment] {
    let gaps = Stretches<Void>([TimeRange(start: .min, end: .max)].removing(coverage))
    let edges = gaps.edges.enumerated().map { $0 }
    return flatMap { segment -> [ClockSegment] in
      guard segment.category == .agent else { return [segment] }
      let inside = edges.after(segment.range.start) { $0 }.prefix { $0.element < segment.range.end }
      return segment.range.split(at: inside.map(\.element)).map { part in
        segment.with(range: part, basis: gaps.contains(part.start) ? .estimated : .observed)
      }
    }
  }
}
