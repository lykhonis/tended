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
      #expect(fourDecimals(line.attentionHours) == expected.attentionHours)
      #expect(abs(fourDecimals(line.agentHours) - expected.agentHours) <= 1)
      #expect(try line.attentionAmount.map(minor) == expected.attentionMinor)
      #expect(try line.agentAmount.map(minor) == expected.agentMinor)
      #expect(line.attentionAmount?.currency == terms.rate?.currency)
      #expect(line.agentAmount?.currency == terms.rate?.currency)
      try check(rows: line.rows, of: line, expected, terms)
    }

    let slotTotal = count.unassigned
    #expect(result.unassigned.attentionSeconds == slotTotal.attention / 1000)
    #expect(result.unassigned.agentSeconds == slotTotal.agent / 1000)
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
      #expect(rows.map(\.kind) == (expected.attentionHours + expected.agentHours > 0 ? [.merged] : []))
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
        guard let rate = count.terms(key.client, key.day).rate else { continue }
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
      #expect(loaded.sessions.map(\.id) == part.sessions.map(\.id))
    }
  }

  /// Rounded to four decimals, halves up.
  private func fourDecimals(_ hours: Decimal) -> Int {
    var value = hours * 10_000
    var rounded = Decimal()
    NSDecimalRound(&rounded, &value, 0, .plain)
    return SlotBilling.whole(rounded)
  }

  /// Fails when an amount is not whole in the smallest unit of its currency.
  private func minor(_ money: Money) throws -> Int {
    try #require(Int((money.amount * Decimal(SlotBilling.unitsPerWhole(money.currency))).description))
  }
}
