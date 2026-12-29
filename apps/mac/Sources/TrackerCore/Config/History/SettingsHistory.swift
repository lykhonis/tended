/// The global settings over all days.
public struct SettingsHistory: Sendable {
  private let idleAfterSeconds: DatedValue<Int>
  private let attendedWaitLimitSeconds: DatedValue<Int>
  private let readingSecondsPer1000Tokens: DatedValue<Int>
  private let readingLimitSeconds: DatedValue<Int>
  private let agentRunLimitSeconds: DatedValue<Int>
  private let roundingStepMinutes: DatedValue<Int>
  private let roundingMode: DatedValue<RoundingMode>

  init(versions: [FromDay<GlobalSettings>]) {
    idleAfterSeconds = DatedValue(ConfigFields.Settings.idleAfterSeconds, in: versions)
    attendedWaitLimitSeconds = DatedValue(ConfigFields.Settings.attendedWaitLimitSeconds, in: versions)
    readingSecondsPer1000Tokens = DatedValue(ConfigFields.Settings.readingSecondsPer1000Tokens, in: versions)
    readingLimitSeconds = DatedValue(ConfigFields.Settings.readingLimitSeconds, in: versions)
    agentRunLimitSeconds = DatedValue(ConfigFields.Settings.agentRunLimitSeconds, in: versions)
    roundingStepMinutes = DatedValue(ConfigFields.Settings.roundingStepMinutes, in: versions)
    roundingMode = DatedValue(ConfigFields.Settings.roundingMode, in: versions)
  }

  public func value(on day: LocalDay) -> GlobalSettings {
    GlobalSettings(
      idleAfterSeconds: idleAfterSeconds.value(on: day),
      attendedWaitLimitSeconds: attendedWaitLimitSeconds.value(on: day),
      readingSecondsPer1000Tokens: readingSecondsPer1000Tokens.value(on: day),
      readingLimitSeconds: readingLimitSeconds.value(on: day),
      agentRunLimitSeconds: agentRunLimitSeconds.value(on: day),
      roundingStepMinutes: roundingStepMinutes.value(on: day),
      roundingMode: roundingMode.value(on: day))
  }
}
