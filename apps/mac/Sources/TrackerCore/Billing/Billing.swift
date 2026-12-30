import Foundation

public enum Billing {
  /// One line for each client, day and project on the clock, in that order. The day of a client is rounded once and
  /// spread over its projects, so a project with very little time can have a line without hours. No line has the title of
  /// a session in `shared`.
  public static func lines(
    clock: [ClockSegment], sessions: [SessionInfo], shared: [SharedSession], settings: SettingsHistory,
    terms: TermsHistory, zones: ZoneHistory
  ) -> [ReportLine] {
    var days = LocalDayLookup(zones: zones)
    var terms = TermsLookup(settings: settings, terms: terms)
    let titles = SessionTitles(sessions)
    let sharedIDs = Set(shared.map(\.sessionID))
    let byDay = clock.inOrder().reduce(into: [LineKey: [ClockSegment]]()) { byDay, segment in
      let day = days.part(at: segment.range.start).day
      byDay[LineKey(day: day, clientID: segment.clientID, projectID: nil), default: []].append(segment)
    }
    return byDay.flatMap { key, segments in
      let terms = terms.terms(clientID: key.clientID, on: key.day)
      let projectIDs = Set(segments.flatMap(\.projectShares).map(\.projectID)).sorted(by: String?.isOrderedBefore)
      let times = ProjectTimes(of: segments, projectIDs: projectIDs)
      let hours = DayHours(times, Rounding(mode: terms.roundingMode, stepMinutes: terms.roundingStepMinutes))
      return projectIDs.enumerated().map { place, projectID in
        let own = segments.filter { $0.projectShares.contains { $0.projectID == projectID } }
        let shares = own.flatMap(\.projectShares).filter { $0.projectID == projectID }
        return ReportLine(
          LineKey(day: key.day, clientID: key.clientID, projectID: projectID), times, hours, place, terms,
          sessionTitles: titles.titles(of: shares.flatMap(\.sessionIDs), without: sharedIDs), segments: own)
      }
    }
    .sorted { $0.key < $1.key }
  }

  /// The top-level sessions with more than one client among the targets of their attention, runs and turns, and those of
  /// their subagents, whether the time is billed or not. First seen first, then by identifier.
  public static func sharedSessions(
    attention: [AttentionSegment], agentRuns: [AgentRun], turns: [TurnTarget], sessions: [SessionInfo]
  ) -> [SharedSession] {
    SessionTitles(sessions).shared(attention: attention, agentRuns: agentRuns, turns: turns)
  }

  /// The lines that do not say the same in both, or are in one only, in the order of lines. The same figures from other
  /// segments, such as those of an import that replaces live facts, are no difference.
  public static func differences(before: [ReportLine], after: [ReportLine]) -> [LineDifference] {
    let old = Dictionary(before.map { ($0.key, $0) }, uniquingKeysWith: { $1 })
    let new = Dictionary(after.map { ($0.key, $0) }, uniquingKeysWith: { $1 })
    let changed = Set(old.keys).union(new.keys).filter { old[$0]?.withoutSegments != new[$0]?.withoutSegments }
    return changed.sorted().map { key in
      LineDifference(
        day: key.day, clientID: key.clientID, projectID: key.projectID, before: old[key], after: new[key])
    }
  }

  /// One total for each client, ordered by its identifier. A line without rows adds no amount, so no total has a
  /// currency that no row has.
  public static func totals(lines: [ReportLine]) -> [ClientTotal] {
    Dictionary(grouping: lines, by: \.clientID).map { clientID, lines in
      let rows = Dictionary(grouping: lines.flatMap(\.rows), by: \.kind)
      return ClientTotal(
        clientID: clientID,
        attentionHours: lines.reduce(0) { $0 + $1.attentionHours },
        agentHours: lines.reduce(0) { $0 + $1.agentHours },
        estimatedAttentionSeconds: lines.reduce(0) { $0 + $1.estimatedAttentionSeconds },
        estimatedAgentSeconds: lines.reduce(0) { $0 + $1.estimatedAgentSeconds },
        rows: [ReportRowKind.attention, .agent, .merged].compactMap { kind in
          rows[kind].map { rows in
            TotalRow(
              kind: kind, hours: rows.reduce(0) { $0 + $1.hours }, amounts: rows.compactMap(\.amount).addedByCurrency)
          }
        },
        amounts: lines.filter { !$0.rows.isEmpty }.flatMap { [$0.attentionAmount, $0.agentAmount] }
          .compactMap(\.self).addedByCurrency)
    }
    .sorted { $0.clientID < $1.clientID }
  }

  /// The month of the day, or the month before during its first 5 days. Both days are included.
  public static func defaultPeriod(today: LocalDay) -> (start: LocalDay, end: LocalDay) {
    // Only days are compared, so any one time zone gives the same.
    let days = ZoneHistory(changes: [])
    let day: Int64 = 86_400_000
    let midnight = { (day: LocalDay) in days.range(of: day).first?.start }
    let firstOfMonth = { (moment: Int64) -> LocalDay in String(days.day(at: moment).prefix(7)) + "-01" }
    // Five days before one of the first five is in the month before, and 31 days after a first in the next one.
    guard let start = midnight(today).map({ firstOfMonth($0 - 5 * day) }),
      let next = midnight(start).flatMap({ midnight(firstOfMonth($0 + 31 * day)) })
    else { preconditionFailure("Not a day: \(today)") }
    return (start, days.day(at: next - 1))
  }
}

/// What a line is for, in the order of a report.
private struct LineKey: Hashable, Comparable {
  let day: LocalDay
  let clientID: String
  let projectID: String?

  static func < (left: LineKey, right: LineKey) -> Bool {
    guard (left.day, left.clientID) == (right.day, right.clientID) else {
      return (left.day, left.clientID) < (right.day, right.clientID)
    }
    return String?.isOrderedBefore(left.projectID, right.projectID)
  }
}

extension ReportLine {
  fileprivate var key: LineKey { LineKey(day: day, clientID: clientID, projectID: projectID) }

  /// What the line says, without where it came from.
  fileprivate var withoutSegments: ReportLine {
    ReportLine(
      day: day, clientID: clientID, projectID: projectID, attentionSeconds: attentionSeconds,
      attendedWaitSeconds: attendedWaitSeconds, agentSeconds: agentSeconds,
      estimatedAttentionSeconds: estimatedAttentionSeconds, estimatedAgentSeconds: estimatedAgentSeconds,
      attentionHours: attentionHours, agentHours: agentHours, attentionAmount: attentionAmount,
      agentAmount: agentAmount, rows: rows, sessionTitles: sessionTitles, segments: [])
  }

  /// `place` is that of the project among the times and the hours.
  fileprivate init(
    _ key: LineKey, _ times: ProjectTimes, _ hours: DayHours, _ place: Int, _ terms: ResolvedTerms,
    sessionTitles: [String], segments: [ClockSegment]
  ) {
    let attention = PricedHours(hours: hours.attention[place], rate: terms.rate)
    // Without a rate the client has no price at all, also when only a rate for the agent is given.
    let agent = PricedHours(hours: hours.agent[place], rate: terms.rate == nil ? nil : terms.agentRate)
    // Each time is made whole on its own, so a part could be a millisecond longer than what it is a part of.
    let estimatedAttention = min(times.estimatedAttention[place], times.attention[place])
    let estimatedAgent = min(times.estimatedAgent[place], times.agent[place])
    self.init(
      day: key.day, clientID: key.clientID, projectID: key.projectID,
      attentionSeconds: Self.seconds(times.attention[place]),
      attendedWaitSeconds: Self.seconds(times.attendedWait[place]), agentSeconds: Self.seconds(times.agent[place]),
      estimatedAttentionSeconds: Self.seconds(estimatedAttention),
      estimatedAgentSeconds: Self.seconds(estimatedAgent),
      attentionHours: attention.hours, agentHours: agent.hours, attentionAmount: attention.amount,
      agentAmount: agent.amount, rows: ReportRow.all(attention, agent, grouping: terms.agentGrouping),
      sessionTitles: sessionTitles, segments: segments)
  }

  /// The whole seconds; what is left of the last one shows nowhere, and the hours still count it.
  private static func seconds(_ milliseconds: Int64) -> Int { Int(milliseconds / 1000) }
}

/// The rounded hours of one category with their price.
private struct PricedHours {
  let hours: Decimal
  let rate: Rate?
  let amount: Money?

  init(hours: Decimal, rate: Rate?) {
    self.hours = hours
    self.rate = rate
    amount = rate.flatMap { Rounding.amount(hours, at: $0) }
  }
}

extension ReportRow {
  /// The one place that decides what a report shows of a line.
  fileprivate static func all(
    _ attention: PricedHours, _ agent: PricedHours, grouping: AgentGrouping
  ) -> [ReportRow] {
    // One, because the prices of a day have one currency. Of two, neither would be the amount of the whole row.
    let added = [attention.amount, agent.amount].compactMap(\.self).addedByCurrency
    let rows =
      switch grouping {
      case .separate:
        [
          ReportRow(kind: .attention, hours: attention.hours, rate: attention.rate, amount: attention.amount),
          ReportRow(kind: .agent, hours: agent.hours, rate: agent.rate, amount: agent.amount),
        ]
      case .merged:
        [
          ReportRow(
            kind: .merged, hours: attention.hours + agent.hours,
            rate: attention.rate == agent.rate ? attention.rate : nil, amount: added.count == 1 ? added.first : nil)
        ]
      }
    return rows.filter { $0.hours > 0 }
  }
}

extension [Money] {
  /// One amount for each currency, ordered by its code. Two currencies are never added.
  fileprivate var addedByCurrency: [Money] {
    Dictionary(grouping: self, by: \.currency)
      .map { currency, amounts in Money(amount: amounts.reduce(0) { $0 + $1.amount }, currency: currency) }
      .sorted { $0.currency < $1.currency }
  }
}
