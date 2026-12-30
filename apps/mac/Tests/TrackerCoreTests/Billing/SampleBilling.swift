import Foundation
import TrackerCore

func decimal(_ text: String) -> Decimal {
  guard let value = Decimal(string: text) else { preconditionFailure("not a number: \(text)") }
  return value
}

func money(_ text: String, _ currency: String = "EUR") -> Money {
  Money(amount: decimal(text), currency: currency)
}

func rate(_ text: String, _ currency: String = "EUR") -> Rate {
  Rate(perHour: decimal(text), currency: currency)
}

/// Stretches on the clock of client A on 5 January, one after the other from 08:00.
struct SampleTime {
  private(set) var segments: [ClockSegment] = []
  private var next = Moment("08:00").milliseconds

  static func time(attention: Int = 0, wait: Int = 0, agent: Int = 0) -> [ClockSegment] {
    var time = SampleTime()
    time.add(.attention, seconds: attention)
    time.add(.attendedWait, seconds: wait)
    time.add(.agent, seconds: agent)
    return time.segments
  }

  /// All of a stretch for one project, or for the client without one.
  static func whole(_ projectID: String?) -> [ProjectShare] {
    [ProjectShare(projectID: projectID, share: 1, sessionIDs: [])]
  }

  mutating func add(
    _ category: ClockCategory, seconds: Int,
    shares: [ProjectShare] = [ProjectShare(projectID: nil, share: 1, sessionIDs: [])],
    basis: Basis = .observed, evidence: [String] = ["fact"]
  ) {
    add(category, milliseconds: Int64(seconds) * 1000, shares: shares, basis: basis, evidence: evidence)
  }

  mutating func add(
    _ category: ClockCategory, milliseconds: Int64,
    shares: [ProjectShare] = [ProjectShare(projectID: nil, share: 1, sessionIDs: [])], basis: Basis = .observed,
    evidence: [String] = ["fact"]
  ) {
    guard milliseconds > 0 else { return }
    let range = TimeRange(start: next, end: next + milliseconds)
    segments.append(
      ClockSegment(
        range: range, clientID: "client-a", category: category, projectShares: shares, basis: basis,
        evidence: evidence))
    next = range.end
  }
}

enum SampleBilling {
  static func lines(
    _ clock: [ClockSegment], _ terms: BillingTerms = .defaults, sessions: [SessionInfo] = [],
    shared: [SharedSession] = []
  ) -> [ReportLine] {
    let config = ConfigHistory(versions: [version(1, document([client("client-a", terms)]), from: "2026-01-01")])
    return lines(clock, config, sessions: sessions, shared: shared)
  }

  static func lines(
    _ clock: [ClockSegment], _ config: ConfigHistory, sessions: [SessionInfo] = [], shared: [SharedSession] = []
  ) -> [ReportLine] {
    Billing.lines(
      clock: clock, sessions: sessions, shared: shared, settings: config.settings, terms: config.terms,
      zones: ZoneHistory(changes: []))
  }

  /// A line of which only what is named matters.
  static func line(
    day: LocalDay = "2026-01-05", client: String = "client-a", project: String? = nil, attention: String = "0",
    agent: String = "0", attentionAmount: Money? = nil, agentAmount: Money? = nil, rows: [ReportRow] = [],
    estimatedAttention: Int = 0, estimatedAgent: Int = 0, titles: [String] = [], segments: [ClockSegment] = []
  ) -> ReportLine {
    ReportLine(
      day: day, clientID: client, projectID: project, attentionSeconds: 0, attendedWaitSeconds: 0, agentSeconds: 0,
      estimatedAttentionSeconds: estimatedAttention, estimatedAgentSeconds: estimatedAgent,
      attentionHours: decimal(attention), agentHours: decimal(agent), attentionAmount: attentionAmount,
      agentAmount: agentAmount, rows: rows, sessionTitles: titles, segments: segments)
  }
}
