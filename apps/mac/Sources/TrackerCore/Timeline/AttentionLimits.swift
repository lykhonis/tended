/// The settings in milliseconds, each with the value of the local day from which it is counted.
struct AttentionLimits {
  let settings: SettingsHistory
  let terms: TermsHistory
  let zones: ZoneHistory

  func idle(at moment: Int64) -> Int64 {
    milliseconds(settings.value(on: zones.day(at: moment)).idleAfterSeconds)
  }

  /// Without a client, the global limit.
  func wait(for target: Target, at moment: Int64) -> Int64 {
    let day = zones.day(at: moment)
    let settings = settings.value(on: day)
    guard case .client(let clientID, _) = target else { return milliseconds(settings.attendedWaitLimitSeconds) }
    return milliseconds(terms.value(clientID: clientID, on: day, settings: settings).attendedWaitLimitSeconds)
  }

  func reading(tokens: Int, at moment: Int64) -> Int64 {
    let settings = settings.value(on: zones.day(at: moment))
    // Seconds for a thousand tokens are milliseconds for one.
    let allowance = Int64(tokens) * Int64(settings.readingSecondsPer1000Tokens)
    return min(allowance, milliseconds(settings.readingLimitSeconds))
  }

  func longestReading(at moment: Int64) -> Int64 {
    milliseconds(settings.value(on: zones.day(at: moment)).readingLimitSeconds)
  }

  private func milliseconds(_ seconds: Int) -> Int64 { Int64(seconds) * 1000 }
}
