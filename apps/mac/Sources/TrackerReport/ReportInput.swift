import TrackerCore

/// What a report shows of one client and period. Every figure in it is already calculated.
public struct ReportInput: Sendable, Equatable {
  public let clientName: String
  public let startDay: LocalDay
  /// Part of the period.
  public let endDay: LocalDay
  /// Those of the client, in the order in which they are shown.
  public let lines: [ReportLine]
  /// nil when the client has no line.
  public let total: ClientTotal?
  /// On the days of the period, of no client. For the owner only, as are the warnings: no file shows it.
  public let unassigned: UnassignedTime
  /// Of the sessions of the client that worked for another one too. For the owner only: no file shows them.
  public let withheldTitles: [String]
  /// By the identifier of the project.
  public let projectNames: [String: String]

  public init(
    clientName: String, startDay: LocalDay, endDay: LocalDay, lines: [ReportLine], total: ClientTotal?,
    unassigned: UnassignedTime, withheldTitles: [String], projectNames: [String: String]
  ) {
    self.clientName = clientName
    self.startDay = startDay
    self.endDay = endDay
    self.lines = lines
    self.total = total
    self.unassigned = unassigned
    self.withheldTitles = withheldTitles
    self.projectNames = projectNames
  }
}

/// Time the owner should look at before the report goes out. The two figures are never added.
public struct ReportWarning: Sendable, Equatable {
  public enum Subject: Sendable, Equatable {
    /// Of no client, so not in the report.
    case unassigned
    /// In the report.
    case estimated
  }

  public let subject: Subject
  public let attentionSeconds: Int
  public let agentSeconds: Int
}

extension ReportInput {
  /// Whether the client had a rate on any day of the report.
  var isPriced: Bool { lines.flatMap(\.rows).contains { $0.rate != nil || $0.amount != nil } }

  /// Unassigned time, then estimated time; only those with any.
  public var warnings: [ReportWarning] {
    [
      ReportWarning(
        subject: .unassigned, attentionSeconds: unassigned.attentionSeconds, agentSeconds: unassigned.agentSeconds),
      ReportWarning(
        subject: .estimated, attentionSeconds: total?.estimatedAttentionSeconds ?? 0,
        agentSeconds: total?.estimatedAgentSeconds ?? 0),
    ].filter { $0.attentionSeconds != 0 || $0.agentSeconds != 0 }
  }

  /// The identifier for a project that has no name any more, so that two projects never look like one.
  func projectName(of line: ReportLine) -> String? {
    line.projectID.map { projectNames[$0] ?? $0 }
  }
}
