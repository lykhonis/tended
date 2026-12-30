import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

/// Random days of one client with up to 40 projects, against a count in whole numbers.
@Suite struct SpreadPropertyTests {
  private struct Day {
    let clock: [ClockSegment]
    let terms: BillingTerms
    /// By project, in the order of a report: whole milliseconds of attention and of agent time.
    let times: [(project: String?, attention: Int, agent: Int)]

    var lines: [ReportLine] { SampleBilling.lines(clock, terms) }
    var resolved: ResolvedTerms {
      ConfigHistory(versions: [version(1, document([client("client-a", terms)]), from: "2026-01-01")])
        .terms.value(clientID: "client-a", on: "2026-01-05", settings: .defaults)
    }

    func grouped(_ grouping: AgentGrouping) -> [ReportLine] {
      SampleBilling.lines(
        clock,
        BillingTerms(
          rate: terms.rate, agentBilled: true, agentRate: terms.agentRate, agentGrouping: grouping,
          attendedWaitBilled: true, attendedWaitLimitSeconds: nil, roundingStepMinutes: terms.roundingStepMinutes,
          roundingMode: terms.roundingMode))
    }
  }

  private static let seeds = 0..<400 as Range<UInt64>

  /// Each stretch is of one project. Some projects have the same time, and some only a few milliseconds.
  private func day(_ random: inout RandomConfigs<SeededGenerator>) -> Day {
    let number = random.chance(20) ? 1 : random.integer(2...40)
    let projects = [nil] + (10...50).map { "p\($0)" }
    let chosen = projects.shuffled(using: &random.generator).prefix(number)
    let equal = random.integer(1...900_000)
    var time = SampleTime()
    var times: [String?: (attention: Int, agent: Int)] = [:]
    for project in chosen {
      for _ in 0..<random.integer(1...3) {
        let length =
          random.chance(40) ? equal : random.integer(1...(random.chance(30) ? 2000 : 86_400_000 / (number * 3)))
        let category = [ClockCategory.attention, .attendedWait, .agent, .agent][random.integer(0...3)]
        time.add(category, milliseconds: Int64(length), shares: SampleTime.whole(project))
        var sum = times[project] ?? (0, 0)
        if category == .agent { sum.agent += length } else { sum.attention += length }
        times[project] = sum
      }
    }
    let currency = ["EUR", "JPY", "KWD"][random.integer(0...2)]
    let price = { (random: inout RandomConfigs<SeededGenerator>) in
      Rate(perHour: Decimal(random.integer(0...9_999_999)) / 10_000, currency: currency)
    }
    let terms = terms(
      random.chance(85) ? price(&random) : nil, agentRate: random.chance(50) ? price(&random) : nil,
      agentGrouping: random.chance(50) ? .separate : .merged,
      roundingStepMinutes: random.chance(50) ? [3, 6, 15, 30][random.integer(0...3)] : random.integer(1...60),
      roundingMode: random.roundingMode())
    let ordered = times.sorted { ($0.key ?? "") < ($1.key ?? "") }
    return Day(
      clock: time.segments, terms: terms, times: ordered.map { ($0.key, $0.value.attention, $0.value.agent) })
  }

  private func day(seed: UInt64) -> Day {
    var random = RandomConfigs(generator: SeededGenerator(seed: seed))
    return day(&random)
  }

  @Test(arguments: seeds)
  func theHoursAreThoseCounted(seed: UInt64) {
    let day = day(seed: seed)
    let lines = day.lines
    let expected = CountedHours(attention: day.times.map(\.attention), agent: day.times.map(\.agent), day.resolved)
    #expect(lines.map(\.projectID) == day.times.map(\.project))
    #expect(lines.map { $0.attentionHours * 100 } == expected.attention.map { Decimal($0) })
    #expect(lines.map { $0.agentHours * 100 } == expected.agent.map { Decimal($0) })
    #expect(lines.allSatisfy { $0.attentionHours >= 0 && $0.agentHours >= 0 })
  }

  /// The same day on one project gives the rounded day.
  @Test(arguments: seeds)
  func theLinesAddUpToTheRoundedDay(seed: UInt64) throws {
    let day = day(seed: seed)
    var whole = SampleTime()
    for segment in day.clock {
      whole.add(segment.category, milliseconds: segment.range.end - segment.range.start)
    }
    let one = SampleBilling.lines(whole.segments, day.terms)
    try #require(one.count == 1)
    #expect(day.lines.reduce(0) { $0 + $1.attentionHours } == one[0].attentionHours)
    #expect(day.lines.reduce(0) { $0 + $1.agentHours } == one[0].agentHours)

    let step = day.resolved.roundingStepMinutes
    guard day.resolved.roundingMode == .up, step % 3 == 0 else { return }
    let time = Decimal(day.times.reduce(0) { $0 + $1.attention + $1.agent }) / 3_600_000
    let hours = one[0].attentionHours + one[0].agentHours
    #expect(time <= hours && hours < time + Decimal(step) / 60)
  }

  @Test(arguments: seeds)
  func moreTimeNeverGivesFewerHours(seed: UInt64) {
    let day = day(seed: seed)
    let lines = day.lines
    let attention = zip(day.times, lines).map { ($0.attention, $1.attentionHours) }
    let agent = zip(day.times, lines).map { ($0.agent, $1.agentHours) }
    for category in [attention, agent] {
      let ordered = category.sorted { $0 < $1 }
      #expect(zip(ordered, ordered.dropFirst()).allSatisfy { $0.1 <= $1.1 })
      #expect(category.allSatisfy { $0.0 > 0 || $0.1 == 0 })
    }
  }

  @Test(arguments: seeds)
  func anAmountIsTheHoursTimesTheRateInBothGroupings(seed: UInt64) {
    let day = day(seed: seed)
    let terms = day.resolved
    let amount = { (hours: Decimal, rate: Rate?) in
      rate.map { rate -> Money in
        let digits = Money.fractionDigits(currency: rate.currency) ?? 0
        var (exact, rounded) = (hours * rate.perHour, Decimal())
        NSDecimalRound(&rounded, &exact, digits, .plain)
        return Money(amount: rounded, currency: rate.currency)
      }
    }
    let (separate, merged) = (day.grouped(.separate), day.grouped(.merged))
    for line in separate + merged {
      #expect(line.attentionAmount == amount(line.attentionHours, terms.rate))
      #expect(line.agentAmount == amount(line.agentHours, terms.rate == nil ? nil : terms.agentRate))
      #expect(line.rows.reduce(0) { $0 + $1.hours } == line.attentionHours + line.agentHours)
      for row in line.rows where row.kind != .merged { #expect(row.amount == amount(row.hours, row.rate)) }
      for row in line.rows where row.kind == .merged {
        let both = [line.attentionAmount, line.agentAmount].compactMap(\.self)
        #expect(row.amount?.amount == (both.isEmpty ? nil : both.reduce(0) { $0 + $1.amount }))
      }
    }
    #expect(Billing.totals(lines: separate).map(\.amounts) == Billing.totals(lines: merged).map(\.amounts))
    for total in Billing.totals(lines: separate) {
      #expect(total.attentionHours == separate.reduce(0) { $0 + $1.attentionHours })
      #expect(total.agentHours == separate.reduce(0) { $0 + $1.agentHours })
    }
  }

  @Test(arguments: seeds)
  func theOrderOfTheSegmentsDoesNotMatter(seed: UInt64) {
    var random = RandomConfigs(generator: SeededGenerator(seed: seed))
    let day = day(&random)
    #expect(SampleBilling.lines(day.clock.shuffled(using: &random.generator), day.terms) == day.lines)
  }
}
