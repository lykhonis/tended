import Foundation

public enum RoundingMode: String, Sendable, Equatable, Codable {
  case up, nearest, none
}

public enum AgentGrouping: String, Sendable, Equatable, Codable {
  case separate, merged
}

public struct Rate: Sendable, Equatable, Codable {
  /// The keys of stored documents and saved reports. Neither is ever rewritten, so they never change.
  private enum CodingKeys: String, CodingKey {
    case perHour = "perHour"
    case currency = "currency"
  }

  /// The full value, up to 4 decimals, never rounded.
  public let perHour: Decimal
  /// An ISO 4217 code.
  public let currency: String

  public init(perHour: Decimal, currency: String) {
    self.perHour = perHour
    self.currency = currency
  }
}

/// An amount, never a rate.
public struct Money: Sendable, Equatable, Codable {
  /// The keys of saved reports. A saved report is never rewritten, so they never change.
  private enum CodingKeys: String, CodingKey {
    case amount = "amount"
    case currency = "currency"
  }

  /// Rounded to the currency's smallest unit, halves up.
  public let amount: Decimal
  /// An ISO 4217 code.
  public let currency: String

  public init(amount: Decimal, currency: String) {
    self.amount = amount
    self.currency = currency
  }
}

/// The global settings, one field each.
public struct GlobalSettings: Sendable, Equatable, Codable {
  public let idleAfterSeconds: Int
  public let attendedWaitLimitSeconds: Int
  public let readingSecondsPer1000Tokens: Int
  public let readingLimitSeconds: Int
  public let agentRunLimitSeconds: Int
  public let roundingStepMinutes: Int
  public let roundingMode: RoundingMode

  public init(
    idleAfterSeconds: Int,
    attendedWaitLimitSeconds: Int,
    readingSecondsPer1000Tokens: Int,
    readingLimitSeconds: Int,
    agentRunLimitSeconds: Int,
    roundingStepMinutes: Int,
    roundingMode: RoundingMode
  ) {
    self.idleAfterSeconds = idleAfterSeconds
    self.attendedWaitLimitSeconds = attendedWaitLimitSeconds
    self.readingSecondsPer1000Tokens = readingSecondsPer1000Tokens
    self.readingLimitSeconds = readingLimitSeconds
    self.agentRunLimitSeconds = agentRunLimitSeconds
    self.roundingStepMinutes = roundingStepMinutes
    self.roundingMode = roundingMode
  }
}

/// A client's terms as written, before global values are filled in.
public struct BillingTerms: Sendable, Equatable, Codable {
  /// The keys of stored documents. A stored document is never rewritten, so they never change.
  private enum CodingKeys: String, CodingKey {
    case rate = "rate"
    case agentBilled = "agentBilled"
    case agentRate = "agentRate"
    case agentGrouping = "agentGrouping"
    case attendedWaitBilled = "attendedWaitBilled"
    case attendedWaitLimitSeconds = "attendedWaitLimitSeconds"
    case roundingStepMinutes = "roundingStepMinutes"
    case roundingMode = "roundingMode"
  }

  public let rate: Rate?
  public let agentBilled: Bool
  /// nil: the client's rate.
  public let agentRate: Rate?
  public let agentGrouping: AgentGrouping
  public let attendedWaitBilled: Bool
  /// nil: the global setting.
  public let attendedWaitLimitSeconds: Int?
  public let roundingStepMinutes: Int?
  public let roundingMode: RoundingMode?

  public init(
    rate: Rate?,
    agentBilled: Bool,
    agentRate: Rate?,
    agentGrouping: AgentGrouping,
    attendedWaitBilled: Bool,
    attendedWaitLimitSeconds: Int?,
    roundingStepMinutes: Int?,
    roundingMode: RoundingMode?
  ) {
    self.rate = rate
    self.agentBilled = agentBilled
    self.agentRate = agentRate
    self.agentGrouping = agentGrouping
    self.attendedWaitBilled = attendedWaitBilled
    self.attendedWaitLimitSeconds = attendedWaitLimitSeconds
    self.roundingStepMinutes = roundingStepMinutes
    self.roundingMode = roundingMode
  }

  /// Every key is needed: a missing one is an error, never a missing value.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    rate = try container.decode(Rate?.self, forKey: .rate)
    agentBilled = try container.decode(Bool.self, forKey: .agentBilled)
    agentRate = try container.decode(Rate?.self, forKey: .agentRate)
    agentGrouping = try container.decode(AgentGrouping.self, forKey: .agentGrouping)
    attendedWaitBilled = try container.decode(Bool.self, forKey: .attendedWaitBilled)
    attendedWaitLimitSeconds = try container.decode(Int?.self, forKey: .attendedWaitLimitSeconds)
    roundingStepMinutes = try container.decode(Int?.self, forKey: .roundingStepMinutes)
    roundingMode = try container.decode(RoundingMode?.self, forKey: .roundingMode)
  }

  /// A missing value is written as null.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(rate, forKey: .rate)
    try container.encode(agentBilled, forKey: .agentBilled)
    try container.encode(agentRate, forKey: .agentRate)
    try container.encode(agentGrouping, forKey: .agentGrouping)
    try container.encode(attendedWaitBilled, forKey: .attendedWaitBilled)
    try container.encode(attendedWaitLimitSeconds, forKey: .attendedWaitLimitSeconds)
    try container.encode(roundingStepMinutes, forKey: .roundingStepMinutes)
    try container.encode(roundingMode, forKey: .roundingMode)
  }
}

/// A client's terms on one day, with global values filled in.
public struct ResolvedTerms: Sendable, Equatable, Codable {
  /// nil when the client has no rate.
  public let rate: Rate?
  public let agentBilled: Bool
  /// The client's rate when no agent rate is set; nil when there is neither.
  public let agentRate: Rate?
  public let agentGrouping: AgentGrouping
  public let attendedWaitBilled: Bool
  public let attendedWaitLimitSeconds: Int
  public let roundingStepMinutes: Int
  public let roundingMode: RoundingMode

  public init(
    rate: Rate?,
    agentBilled: Bool,
    agentRate: Rate?,
    agentGrouping: AgentGrouping,
    attendedWaitBilled: Bool,
    attendedWaitLimitSeconds: Int,
    roundingStepMinutes: Int,
    roundingMode: RoundingMode
  ) {
    self.rate = rate
    self.agentBilled = agentBilled
    self.agentRate = agentRate
    self.agentGrouping = agentGrouping
    self.attendedWaitBilled = attendedWaitBilled
    self.attendedWaitLimitSeconds = attendedWaitLimitSeconds
    self.roundingStepMinutes = roundingStepMinutes
    self.roundingMode = roundingMode
  }
}
