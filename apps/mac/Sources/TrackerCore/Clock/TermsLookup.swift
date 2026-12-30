/// The terms of a client on a day, each resolved once.
struct TermsLookup {
  private struct Key: Hashable {
    let clientID: String
    let day: LocalDay
  }

  private let settings: SettingsHistory
  private let terms: TermsHistory
  private var known: [Key: ResolvedTerms] = [:]

  init(settings: SettingsHistory, terms: TermsHistory) {
    self.settings = settings
    self.terms = terms
  }

  mutating func terms(clientID: String, on day: LocalDay) -> ResolvedTerms {
    let key = Key(clientID: clientID, day: day)
    if let resolved = known[key] { return resolved }
    let resolved = terms.value(clientID: clientID, on: day, settings: settings.value(on: day))
    known[key] = resolved
    return resolved
  }
}
