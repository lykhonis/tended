import Foundation
import TrackerCore

enum SampleConfig {
  static func rate(_ text: String, _ currency: String = "EUR") -> Rate {
    guard let perHour = Decimal(string: text) else { preconditionFailure("not a number: \(text)") }
    return Rate(perHour: perHour, currency: currency)
  }

  /// Client A with a folder and that rate.
  static func document(rate text: String) -> ConfigDocument {
    let defaults = BillingTerms.defaults
    let terms = BillingTerms(
      rate: rate(text), agentBilled: defaults.agentBilled, agentRate: nil, agentGrouping: defaults.agentGrouping,
      attendedWaitBilled: defaults.attendedWaitBilled, attendedWaitLimitSeconds: nil, roundingStepMinutes: nil,
      roundingMode: nil)
    return ConfigDocument(
      settings: .defaults,
      clients: [
        ConfigClient(
          id: "client-a", name: "Client A", archived: false, terms: terms, projects: [],
          folders: [ConfigFolder(path: "/work/a", projectID: nil)], sites: [], apps: [])
      ], ignoredFolders: [], sharedFolders: [], ignoredSites: [], ignoredApps: [], capture: .defaults)
  }
}

enum SampleCorrections {
  static func assign(
    _ id: String, to client: String, project: String? = nil, session: String? = "ses_first", createdAt: Int64 = 30
  ) -> Correction {
    Correction(
      id: id, kind: .assign, sessionID: session, startAt: 10, endAt: 20, clientID: client, projectID: project,
      createdAt: createdAt, revertedAt: nil)
  }

  static func exclude(_ id: String, session: String = "ses_first", createdAt: Int64 = 30) -> Correction {
    Correction(
      id: id, kind: .exclude, sessionID: session, startAt: nil, endAt: nil, clientID: nil, projectID: nil,
      createdAt: createdAt, revertedAt: nil)
  }
}

enum SampleReport {
  /// A line with a segment, and with numbers that a floating-point number does not hold.
  static func line(
    client: String = "client-a", project: String? = "website", hours: Decimal = Decimal(string: "0.0833333333") ?? 0
  ) -> ReportLine {
    let amount = Money(amount: Decimal(string: "98765432109876543.21") ?? 0, currency: "EUR")
    let rate = SampleConfig.rate("49.4001")
    return ReportLine(
      day: "2026-01-05", clientID: client, projectID: project, attentionSeconds: 300, attendedWaitSeconds: 0,
      agentSeconds: 0, estimatedAttentionSeconds: 0, estimatedAgentSeconds: 0, attentionHours: hours, agentHours: 0,
      attentionAmount: amount, agentAmount: nil,
      rows: [ReportRow(kind: .attention, hours: hours, rate: rate, amount: amount)], sessionTitles: ["Price list"],
      segments: [
        ClockSegment(
          range: TimeRange(start: 1000, end: 301_000), clientID: client, category: .attention,
          projectShares: [ProjectShare(projectID: project, share: 1, sessionIDs: ["ses_first"])], basis: .observed,
          evidence: ["input-1"])
      ])
  }
}
