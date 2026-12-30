import Foundation
import Testing
import TrackerCore

/// Random days, checked against a count of every ten seconds.
@Suite struct BillingPropertyTests {
  private static let seeds = 0..<150 as Range<UInt64>
  private let whole = RandomAttention.whole

  private func result(_ day: AttentionDay, _ range: TimeRange) -> CalculationResult {
    Calculation.run(
      CalculationInput(
        observations: day.observations, imports: [], appRuns: day.appRuns, corrections: day.corrections,
        config: day.config, range: range, now: day.now))
  }

  @Test(arguments: seeds)
  func linesAndTotalsAreThoseCountedSlotBySlot(seed: UInt64) throws {
    var random = RandomBilling(seed: seed)
    let day = random.day()
    let result = result(day, whole)
    let count = SlotBilling(day, in: whole)
    let keys = count.times.keys.sorted()
    #expect(
      result.lines.map { SlotBilling.Key(day: $0.day, client: $0.clientID, project: $0.projectID) } == keys)
    try #require(result.lines.count == keys.count)

    for (line, key) in zip(result.lines, keys) {
      let expected = count.line(key)
      let seconds = [
        (line.attentionSeconds, expected.time.attention), (line.attendedWaitSeconds, expected.time.wait),
        (line.agentSeconds, expected.time.agent),
        (line.estimatedAttentionSeconds, expected.time.estimatedAttention),
        (line.estimatedAgentSeconds, expected.time.estimatedAgent),
      ]
      for (counted, time) in seconds { #expect(counted == time / (1000 * SlotBilling.parts)) }

      let terms = count.terms(key.client, key.day)
      #expect(try hundredths(line.attentionHours) == expected.attentionHours)
      #expect(try hundredths(line.agentHours) == expected.agentHours)
      #expect(try line.attentionAmount.map(minor) == expected.attentionMinor)
      #expect(try line.agentAmount.map(minor) == expected.agentMinor)
      #expect(line.attentionAmount?.currency == terms.rate?.currency)
      #expect(line.agentAmount?.currency == terms.rate?.currency)
      try check(rows: line.rows, of: line, expected, terms)
    }

    let unassigned = count.unassigned.sorted { $0.key < $1.key }.map { day, time in
      UnassignedDay(
        day: day, time: UnassignedTime(attentionSeconds: time.attention / 1000, agentSeconds: time.agent / 1000))
    }
    #expect(result.unassigned == unassigned)
    try check(totals: Billing.totals(lines: result.lines), of: keys, count)
  }

  private func check(
    rows: [ReportRow], of line: ReportLine, _ expected: SlotBilling.Line, _ terms: ResolvedTerms
  ) throws {
    switch terms.agentGrouping {
    case .separate:
      var kinds: [ReportRowKind] = []
      if expected.attentionHours > 0 { kinds.append(.attention) }
      if expected.agentHours > 0 { kinds.append(.agent) }
      #expect(rows.map(\.kind) == kinds)
      for row in rows {
        let isAttention = row.kind == .attention
        #expect(row.hours == (isAttention ? line.attentionHours : line.agentHours))
        #expect(row.rate == (isAttention ? terms.rate : terms.agentRate))
        #expect(try row.amount.map(minor) == (isAttention ? expected.attentionMinor : expected.agentMinor))
      }
    case .merged:
      #expect(rows.map(\.kind) == (expected.hasRow ? [.merged] : []))
      for row in rows {
        #expect(row.rate == (terms.rate == terms.agentRate ? terms.rate : nil))
        let added = expected.attentionMinor.flatMap { one in expected.agentMinor.map { one + $0 } }
        #expect(try row.amount.map(minor) == added)
      }
    }
  }

  private func check(totals: [ClientTotal], of keys: [SlotBilling.Key], _ count: SlotBilling) throws {
    #expect(totals.map(\.clientID) == Set(keys.map(\.client)).sorted())
    for total in totals {
      var amounts: [String: Int] = [:]
      var estimated = (attention: 0, agent: 0)
      for key in keys where key.client == total.clientID {
        let line = count.line(key)
        estimated.attention += line.time.estimatedAttention / (1000 * SlotBilling.parts)
        estimated.agent += line.time.estimatedAgent / (1000 * SlotBilling.parts)
        guard line.hasRow, let rate = count.terms(key.client, key.day).rate else { continue }
        amounts[rate.currency, default: 0] += (line.attentionMinor ?? 0) + (line.agentMinor ?? 0)
      }
      #expect(total.estimatedAttentionSeconds == estimated.attention)
      #expect(total.estimatedAgentSeconds == estimated.agent)
      #expect(total.amounts.map(\.currency) == amounts.keys.sorted())
      for amount in total.amounts { #expect(try minor(amount) == amounts[amount.currency]) }
    }
  }

  @Test(arguments: seeds)
  func whatALineAndATotalPromise(seed: UInt64) {
    var random = RandomBilling(seed: seed)
    let day = random.day()
    let result = result(day, whole)
    for line in result.lines {
      let terms = day.config.terms.value(
        clientID: line.clientID, on: line.day, settings: day.config.settings.value(on: line.day))
      #expect(line.rows.reduce(0) { $0 + $1.hours } == line.attentionHours + line.agentHours)
      #expect(line.rows.allSatisfy { $0.hours > 0 })
      #expect(line.attentionHours >= 0 && line.agentHours >= 0)
      #expect((line.attentionAmount == nil) == (terms.rate == nil))
      #expect((line.agentAmount == nil) == (terms.rate == nil))
      #expect(line.attentionAmount?.currency == line.agentAmount?.currency)
      #expect(line.attendedWaitSeconds <= line.attentionSeconds)
      #expect(line.estimatedAttentionSeconds <= line.attentionSeconds)
      #expect(line.estimatedAgentSeconds <= line.agentSeconds)
      #expect(!line.segments.isEmpty)
    }
    for total in Billing.totals(lines: result.lines) {
      let lines = result.lines.filter { $0.clientID == total.clientID }
      #expect(total.attentionHours == lines.reduce(0) { $0 + $1.attentionHours })
      #expect(total.agentHours == lines.reduce(0) { $0 + $1.agentHours })
      #expect(total.rows.reduce(0) { $0 + $1.hours } == total.attentionHours + total.agentHours)
      for amount in total.amounts {
        let ofRows = total.rows.flatMap(\.amounts).filter { $0.currency == amount.currency }
        #expect(ofRows.reduce(0) { $0 + $1.amount } == amount.amount)
      }
    }
  }

  @Test(arguments: seeds)
  func theClockOfAClientFitsInAnyRangeAndNamesItsFacts(seed: UInt64) {
    var random = RandomBilling(seed: seed)
    let day = random.day()
    let known = Set(day.observations.map(\.id) + day.corrections.map(\.id))
    for range in [whole, random.range(), random.range()] {
      let clock = result(day, range).clock
      for (_, segments) in Dictionary(grouping: clock, by: \.clientID) {
        #expect(zip(segments, segments.dropFirst()).allSatisfy { $0.range.end <= $1.range.start })
        #expect(segments.reduce(0) { $0 + $1.range.end - $1.range.start } <= range.end - range.start)
      }
      for segment in clock {
        #expect(range.start <= segment.range.start && segment.range.end <= range.end)
        #expect(day.zones.day(at: segment.range.start) == day.zones.day(at: segment.range.end - 1))
        #expect(!segment.evidence.isEmpty && known.isSuperset(of: segment.evidence))
        #expect(segment.projectShares.reduce(0) { $0 + $1.share } == 1)
        for share in segment.projectShares {
          #expect(share.sessionIDs == sessions(of: share.projectID, in: segment, day))
        }
      }
    }
  }

  /// Those of the runs, or of the attention, that go on when the segment starts.
  private func sessions(of projectID: String?, in segment: ClockSegment, _ day: AttentionDay) -> [String] {
    let target = Target.client(clientID: segment.clientID, projectID: projectID)
    let moment = segment.range.start
    if segment.category == .agent {
      let runs = day.runs.filter {
        !$0.automation && $0.target == target && $0.range.start <= moment && moment < $0.range.end
      }
      return Set(runs.map(\.sessionID)).sorted()
    }
    let attention = day.attention(in: whole).filter { $0.range.start <= moment && moment < $0.range.end }
    return attention.filter { $0.target == target }.compactMap(\.sessionID)
  }

  /// Every client that a run, attention or a prompt in the range was for, by top-level session. With the first prompt
  /// also the one the session was for until then, unless it was certainly new and unused.
  private func clients(_ day: AttentionDay, in range: TimeRange) -> [String: Set<String>] {
    let topLevelIDs = Dictionary(uniqueKeysWithValues: day.sessions.map { ($0.id, $0.topLevelID) })
    let runs = day.runs.filter { $0.range.start < range.end && range.start < $0.range.end }
      .map { ($0.sessionID, $0.target) }
    let attention = day.attention(in: range).compactMap { segment in segment.sessionID.map { ($0, segment.target) } }
    let prompts = day.observations.compactMap { observation -> (String, Target)? in
      guard observation.data.kind == .promptSent, let id = observation.sessionID, topLevelIDs[id] == id,
        range.start <= observation.at, observation.at < range.end, observation.at <= day.now
      else { return nil }
      return (id, day.targets.decision(sessionID: id, at: observation.at).target)
    }
    let before = day.sessions.compactMap { session -> (String, Target)? in
      let prompts = day.observations.filter { $0.data.kind == .promptSent && $0.sessionID == session.id }
      guard session.topLevelID == session.id, let first = prompts.map(\.at).min(), session.firstSeenAt < first,
        range.start <= first, first < range.end, first <= day.now, !isNewAndUnused(session, at: first, day)
      else { return nil }
      return (session.id, day.targets.decision(sessionID: session.id, at: session.firstSeenAt).target)
    }
    return (runs + attention + prompts + before).reduce(into: [:]) { clients, use in
      guard case .client(let clientID, _) = use.1 else { return }
      clients[topLevelIDs[use.0] ?? use.0, default: []].insert(clientID)
    }
  }

  /// These sessions are seen once or twice: all at once, or first without a title.
  private func isNewAndUnused(_ session: SessionInfo, at prompt: Int64, _ day: AttentionDay) -> Bool {
    let family = Set(day.sessions.filter { $0.topLevelID == session.id }.map(\.id))
    let work: Set<ObservationKind> = [.runStarted, .runAlive, .runEnded, .responseFinished]
    let isUsed = day.observations.contains {
      $0.at < prompt && work.contains($0.data.kind) && family.contains($0.sessionID ?? "")
    }
    let seen = day.observations.compactMap { observation -> (at: Int64, facts: SessionFacts)? in
      guard observation.sessionID == session.id, case .sessionSeen(let facts) = observation.data else { return nil }
      return (observation.at, facts)
    }
    guard !isUsed, let named = seen.first(where: { $0.facts.title != nil }), named.at > prompt,
      let unnamed = seen.first(where: { $0.facts.title == nil && $0.facts.createdAt != nil })
    else { return !isUsed && seen.allSatisfy { $0.facts.title == nil } }
    return named.facts.createdAt == nil || unnamed.at >= prompt
  }

  @Test(arguments: seeds)
  func noLineHasTheTitleOfASessionOfTwoClients(seed: UInt64) {
    var random = RandomBilling(seed: seed)
    let day = random.day()
    let topLevelIDs = Dictionary(uniqueKeysWithValues: day.sessions.map { ($0.id, $0.topLevelID) })
    for range in [whole, random.range()] {
      let result = result(day, range)
      let shared = clients(day, in: range).filter { $0.value.count > 1 }
      let listed = day.sessions.filter { shared[$0.id] != nil }.map {
        SharedSession(sessionID: $0.id, title: $0.title, clientIDs: (shared[$0.id] ?? []).sorted())
      }
      #expect(result.sharedSessions == listed)
      for line in result.lines {
        let used = line.segments.flatMap(\.projectShares).filter { $0.projectID == line.projectID }
          .flatMap(\.sessionIDs).compactMap { topLevelIDs[$0] }
        let titles = Set(used).filter { shared[$0] == nil }.map(RandomBilling.title)
        #expect(line.sessionTitles.sorted() == titles.sorted())
      }
    }
  }

  @Test(arguments: seeds)
  func theOrderOfTheInputDoesNotMatter(seed: UInt64) {
    var random = RandomBilling(seed: seed)
    let day = random.day()
    #expect(result(random.shuffled(day), whole) == result(day, whole))
  }

  /// A part gives what is cut out of the whole, also when only what the part needs is loaded. In the
  /// seeds named, a state that was on at the earliest observation loaded ended before the part.
  @Test(arguments: Array(seeds) + [462, 1646, 2179])
  func aRangeGivesThatPartOfTheWhole(seed: UInt64) {
    var random = RandomBilling(seed: seed)
    let day = random.day()
    let all = result(day, whole)
    for range in [random.range(), random.range()] {
      let expected = all.clock.compactMap { segment -> ClockSegment? in
        let cut = TimeRange(start: max(segment.range.start, range.start), end: min(segment.range.end, range.end))
        guard cut.start < cut.end else { return nil }
        return ClockSegment(
          range: cut, clientID: segment.clientID, category: segment.category, projectShares: segment.projectShares,
          basis: segment.basis, evidence: segment.evidence)
      }
      .sorted { ($0.range.start, $0.clientID) < ($1.range.start, $1.clientID) }
      let part = result(day, range)
      #expect(part.clock == expected)
      let runsInOrder = part.agentRuns.sorted { ($0.range.start, $0.sessionID) < ($1.range.start, $1.sessionID) }
      #expect(part.agentRuns == runsInOrder)
      let loaded = result(day.with(LoadedPart(day, range).observations), range)
      #expect(loaded.clock == part.clock)
      #expect(loaded.agentRuns == part.agentRuns)
      #expect(loaded.lines == part.lines)
      #expect(loaded.unassigned == part.unassigned)
      #expect(loaded.sharedSessions == part.sharedSessions)
      #expect(loaded.sessions.map(\.id) == part.sessions.map(\.id))
    }
  }

  /// Fails when the hours have more than two decimals.
  private func hundredths(_ hours: Decimal) throws -> Int {
    try #require(Int((hours * 100).description))
  }

  /// Fails when an amount is not whole in the smallest unit of its currency.
  private func minor(_ money: Money) throws -> Int {
    try #require(Int((money.amount * Decimal(SlotBilling.unitsPerWhole(money.currency))).description))
  }
}
