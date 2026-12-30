import Foundation

/// The texts are those of saved reports, so they never change.
public enum ReportRowKind: String, Sendable, Equatable, Codable {
  case attention = "attention"
  case agent = "agent"
  case merged = "merged"
}

/// What a report shows of a line. Made only by `Billing.lines`; a report adds nothing to it.
public struct ReportRow: Sendable, Equatable, Codable {
  /// The keys of saved reports. A saved report is never rewritten, so they never change.
  private enum CodingKeys: String, CodingKey {
    case kind = "kind"
    case hours = "hours"
    case rate = "rate"
    case amount = "amount"
  }

  public let kind: ReportRowKind
  /// For `merged`, the hours of attention and of the agent added.
  public let hours: Decimal
  /// The rate the amount was calculated with. For `merged`, only when both categories have the same rate.
  public let rate: Rate?
  /// nil when the client has no rate. For `merged`, the two amounts added.
  public let amount: Money?

  public init(kind: ReportRowKind, hours: Decimal, rate: Rate?, amount: Money?) {
    self.kind = kind
    self.hours = hours
    self.rate = rate
    self.amount = amount
  }

  /// Every key is needed: a missing one is an error, never a missing value.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    kind = try container.decode(ReportRowKind.self, forKey: .kind)
    hours = try container.decode(Decimal.self, forKey: .hours)
    rate = try container.decode(Rate?.self, forKey: .rate)
    amount = try container.decode(Money?.self, forKey: .amount)
  }

  /// A missing value is written as null.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(kind, forKey: .kind)
    try container.encode(hours, forKey: .hours)
    try container.encode(rate, forKey: .rate)
    try container.encode(amount, forKey: .amount)
  }
}

/// One client, day and project. The seconds are whole seconds of time that was not rounded; the hours are the line's part
/// of the rounded day of the client, with two decimals.
public struct ReportLine: Sendable, Equatable, Codable {
  /// The keys of saved reports. A saved report is never rewritten, so they never change.
  private enum CodingKeys: String, CodingKey {
    case day = "day"
    case clientID = "clientID"
    case projectID = "projectID"
    case attentionSeconds = "attentionSeconds"
    case attendedWaitSeconds = "attendedWaitSeconds"
    case agentSeconds = "agentSeconds"
    case estimatedAttentionSeconds = "estimatedAttentionSeconds"
    case estimatedAgentSeconds = "estimatedAgentSeconds"
    case attentionHours = "attentionHours"
    case agentHours = "agentHours"
    case attentionAmount = "attentionAmount"
    case agentAmount = "agentAmount"
    case rows = "rows"
    case sessionTitles = "sessionTitles"
    case segments = "segments"
  }

  public let day: LocalDay
  public let clientID: String
  public let projectID: String?
  /// Includes attended wait that is billed.
  public let attentionSeconds: Int
  /// Part of `attentionSeconds`.
  public let attendedWaitSeconds: Int
  public let agentSeconds: Int
  /// Part of `attentionSeconds`.
  public let estimatedAttentionSeconds: Int
  /// Part of `agentSeconds`.
  public let estimatedAgentSeconds: Int
  public let attentionHours: Decimal
  public let agentHours: Decimal
  /// nil when the client has no rate.
  public let attentionAmount: Money?
  /// nil when the client has no rate.
  public let agentAmount: Money?
  public let rows: [ReportRow]
  /// Of the top-level sessions behind the segments, first seen first, each once. A session that worked for more than one
  /// client is left out.
  public let sessionTitles: [String]
  /// The segments this line was built from, each with its evidence.
  public let segments: [ClockSegment]

  public init(
    day: LocalDay, clientID: String, projectID: String?, attentionSeconds: Int, attendedWaitSeconds: Int,
    agentSeconds: Int, estimatedAttentionSeconds: Int, estimatedAgentSeconds: Int, attentionHours: Decimal,
    agentHours: Decimal, attentionAmount: Money?, agentAmount: Money?, rows: [ReportRow], sessionTitles: [String],
    segments: [ClockSegment]
  ) {
    self.day = day
    self.clientID = clientID
    self.projectID = projectID
    self.attentionSeconds = attentionSeconds
    self.attendedWaitSeconds = attendedWaitSeconds
    self.agentSeconds = agentSeconds
    self.estimatedAttentionSeconds = estimatedAttentionSeconds
    self.estimatedAgentSeconds = estimatedAgentSeconds
    self.attentionHours = attentionHours
    self.agentHours = agentHours
    self.attentionAmount = attentionAmount
    self.agentAmount = agentAmount
    self.rows = rows
    self.sessionTitles = sessionTitles
    self.segments = segments
  }

  /// Every key is needed: a missing one is an error, never a missing value.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    day = try container.decode(LocalDay.self, forKey: .day)
    clientID = try container.decode(String.self, forKey: .clientID)
    projectID = try container.decode(String?.self, forKey: .projectID)
    attentionSeconds = try container.decode(Int.self, forKey: .attentionSeconds)
    attendedWaitSeconds = try container.decode(Int.self, forKey: .attendedWaitSeconds)
    agentSeconds = try container.decode(Int.self, forKey: .agentSeconds)
    estimatedAttentionSeconds = try container.decode(Int.self, forKey: .estimatedAttentionSeconds)
    estimatedAgentSeconds = try container.decode(Int.self, forKey: .estimatedAgentSeconds)
    attentionHours = try container.decode(Decimal.self, forKey: .attentionHours)
    agentHours = try container.decode(Decimal.self, forKey: .agentHours)
    attentionAmount = try container.decode(Money?.self, forKey: .attentionAmount)
    agentAmount = try container.decode(Money?.self, forKey: .agentAmount)
    rows = try container.decode([ReportRow].self, forKey: .rows)
    sessionTitles = try container.decode([String].self, forKey: .sessionTitles)
    segments = try container.decode([ClockSegment].self, forKey: .segments)
  }

  /// A missing value is written as null.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(day, forKey: .day)
    try container.encode(clientID, forKey: .clientID)
    try container.encode(projectID, forKey: .projectID)
    try container.encode(attentionSeconds, forKey: .attentionSeconds)
    try container.encode(attendedWaitSeconds, forKey: .attendedWaitSeconds)
    try container.encode(agentSeconds, forKey: .agentSeconds)
    try container.encode(estimatedAttentionSeconds, forKey: .estimatedAttentionSeconds)
    try container.encode(estimatedAgentSeconds, forKey: .estimatedAgentSeconds)
    try container.encode(attentionHours, forKey: .attentionHours)
    try container.encode(agentHours, forKey: .agentHours)
    try container.encode(attentionAmount, forKey: .attentionAmount)
    try container.encode(agentAmount, forKey: .agentAmount)
    try container.encode(rows, forKey: .rows)
    try container.encode(sessionTitles, forKey: .sessionTitles)
    try container.encode(segments, forKey: .segments)
  }
}

/// A line that is not the same in two calculations. nil where a side does not have it.
public struct LineDifference: Sendable, Equatable, Codable {
  public let day: LocalDay
  public let clientID: String
  public let projectID: String?
  public let before: ReportLine?
  public let after: ReportLine?

  public init(day: LocalDay, clientID: String, projectID: String?, before: ReportLine?, after: ReportLine?) {
    self.day = day
    self.clientID = clientID
    self.projectID = projectID
    self.before = before
    self.after = after
  }
}
