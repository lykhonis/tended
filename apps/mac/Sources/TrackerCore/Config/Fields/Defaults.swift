import Foundation

extension GlobalSettings {
  public static let defaults = GlobalSettings(
    idleAfterSeconds: ConfigFields.Settings.idleAfterSeconds.defaultValue,
    attendedWaitLimitSeconds: ConfigFields.Settings.attendedWaitLimitSeconds.defaultValue,
    readingSecondsPer1000Tokens: ConfigFields.Settings.readingSecondsPer1000Tokens.defaultValue,
    readingLimitSeconds: ConfigFields.Settings.readingLimitSeconds.defaultValue,
    agentRunLimitSeconds: ConfigFields.Settings.agentRunLimitSeconds.defaultValue,
    roundingStepMinutes: ConfigFields.Settings.roundingStepMinutes.defaultValue,
    roundingMode: ConfigFields.Settings.roundingMode.defaultValue)
}

extension BillingTerms {
  public static let defaults = BillingTerms(
    rate: Rate(ConfigFields.Terms.rate.defaultValue, ConfigFields.Terms.currency.defaultValue),
    agentBilled: ConfigFields.Terms.agentBilled.defaultValue,
    agentRate: Rate(ConfigFields.Terms.agentRate.defaultValue, ConfigFields.Terms.currency.defaultValue),
    agentGrouping: ConfigFields.Terms.agentGrouping.defaultValue,
    attendedWaitBilled: ConfigFields.Terms.attendedWaitBilled.defaultValue,
    attendedWaitLimitSeconds: ConfigFields.Terms.attendedWaitLimitSeconds.defaultValue,
    roundingStepMinutes: ConfigFields.Terms.roundingStepMinutes.defaultValue,
    roundingMode: ConfigFields.Terms.roundingMode.defaultValue)
}

extension Rate {
  /// The rate that the two keys of the file make; nil when either is missing.
  init?(_ perHour: Decimal?, _ currency: String?) {
    guard let perHour, let currency else { return nil }
    self.init(perHour: perHour, currency: currency)
  }
}
