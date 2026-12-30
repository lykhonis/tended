import Foundation

/// The rows of one kind added up.
public struct TotalRow: Sendable, Equatable, Codable {
  /// The keys of saved reports. A saved report is never rewritten, so they never change.
  private enum CodingKeys: String, CodingKey {
    case kind = "kind"
    case hours = "hours"
    case amounts = "amounts"
  }

  public let kind: ReportRowKind
  public let hours: Decimal
  /// One for each currency, ordered by its code; empty when no row of the kind has an amount.
  public let amounts: [Money]

  public init(kind: ReportRowKind, hours: Decimal, amounts: [Money]) {
    self.kind = kind
    self.hours = hours
    self.amounts = amounts
  }
}

/// The lines of one client added up. Rounded hours are added and never rounded again.
public struct ClientTotal: Sendable, Equatable, Codable {
  /// The keys of saved reports. A saved report is never rewritten, so they never change.
  private enum CodingKeys: String, CodingKey {
    case clientID = "clientID"
    case attentionHours = "attentionHours"
    case agentHours = "agentHours"
    case estimatedAttentionSeconds = "estimatedAttentionSeconds"
    case estimatedAgentSeconds = "estimatedAgentSeconds"
    case rows = "rows"
    case amounts = "amounts"
  }

  public let clientID: String
  public let attentionHours: Decimal
  public let agentHours: Decimal
  public let estimatedAttentionSeconds: Int
  public let estimatedAgentSeconds: Int
  /// One for each kind among the rows of the lines, in the order attention, agent, merged.
  public let rows: [TotalRow]
  /// Every amount of the lines that have a row, added, one for each currency, ordered by its code; empty without a rate.
  public let amounts: [Money]

  public init(
    clientID: String, attentionHours: Decimal, agentHours: Decimal, estimatedAttentionSeconds: Int,
    estimatedAgentSeconds: Int, rows: [TotalRow], amounts: [Money]
  ) {
    self.clientID = clientID
    self.attentionHours = attentionHours
    self.agentHours = agentHours
    self.estimatedAttentionSeconds = estimatedAttentionSeconds
    self.estimatedAgentSeconds = estimatedAgentSeconds
    self.rows = rows
    self.amounts = amounts
  }
}
