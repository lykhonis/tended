import Foundation

public enum RoundingMode: String, Sendable, Equatable, Codable {
  case up, nearest, none
}

public enum AgentGrouping: String, Sendable, Equatable, Codable {
  case separate, merged
}

public struct Rate: Sendable, Equatable, Codable {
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
