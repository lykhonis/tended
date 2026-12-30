import Foundation
import TrackerCore
import TrackerReport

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

func row(_ kind: ReportRowKind, _ hours: String, _ rate: Rate? = nil, _ amount: Money? = nil) -> ReportRow {
  ReportRow(kind: kind, hours: decimal(hours), rate: rate, amount: amount)
}

enum SampleReport {
  static let noTime = UnassignedTime(attentionSeconds: 0, agentSeconds: 0)

  /// A line whose fields agree with its rows. Its segment holds what no report may show.
  static func line(
    on day: LocalDay = "2026-01-05", client: String = "client-a", project: String? = nil, _ rows: [ReportRow],
    estimatedAttention: Int = 0, estimatedAgent: Int = 0, titles: [String] = []
  ) -> ReportLine {
    let attention = rows.first { $0.kind != .agent }
    let agent = rows.first { $0.kind == .agent }
    return ReportLine(
      day: day, clientID: client, projectID: project, attentionSeconds: 86_111, attendedWaitSeconds: 86_222,
      agentSeconds: 86_333, estimatedAttentionSeconds: estimatedAttention, estimatedAgentSeconds: estimatedAgent,
      attentionHours: attention?.hours ?? 0, agentHours: agent?.hours ?? 0, attentionAmount: attention?.amount,
      agentAmount: agent?.amount, rows: rows, sessionTitles: titles,
      segments: [
        ClockSegment(
          range: TimeRange(start: 1_767_600_000_000, end: 1_767_600_086_111), clientID: client, category: .attention,
          projectShares: [ProjectShare(projectID: project, share: 1, sessionIDs: ["secret-session"])],
          basis: .observed, evidence: ["secret-evidence"])
      ])
  }

  static func report(
    client: String = "Client A", from start: LocalDay = "2026-01-05", to end: LocalDay = "2026-01-05",
    _ lines: [ReportLine], unassigned: UnassignedTime = noTime, withheld: [String] = [],
    projects: [String: String] = [:]
  ) -> ReportInput {
    ReportInput(
      clientName: client, startDay: start, endDay: end, lines: lines, total: Billing.totals(lines: lines).first,
      unassigned: unassigned, withheldTitles: withheld, projectNames: projects)
  }

  /// 10.5 × 120 = 1260 and 1.75 × 120 = 210, together 12.25 h and 1470. 0.25 × 45.5025 = 11.375625, so 11.38.
  static let twoWeeks = report(
    client: "Müller & Söhne | Example", from: "2026-01-05", to: "2026-01-16",
    [
      line(
        [
          row(.attention, "10.5", rate("120"), money("1260")),
          row(.agent, "0.25", rate("45.5025"), money("11.38")),
        ], estimatedAttention: 600, titles: ["Price list, part 1", "Say \"hello\" <b>loudly</b>"]),
      line(
        on: "2026-01-16", project: "shop", [row(.attention, "1.75", rate("120"), money("210"))],
        estimatedAttention: 300,
        estimatedAgent: 59, titles: ["=SUM(A1:A9)", "1. Start page"]),
    ],
    unassigned: UnassignedTime(attentionSeconds: 3661, agentSeconds: 93_600), withheld: ["Withheld title"],
    projects: ["shop": "Shop, new"])
}
