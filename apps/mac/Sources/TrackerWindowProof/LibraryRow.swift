struct LibraryRow {
  let bundle: SignedBundle
  let system: ProofSystem

  func run() -> RowResult {
    switch system.signature() {
    case .hardened: break
    case .notHardened: return result(.skipped, "The bundle is not hardened")
    case .unreadable(let status):
      return result(.skipped, "The bundle counts as not hardened: its signature could not be read (\(status))")
    }
    switch system.probe(false) {
    case .loaded: return result(.skipped, "The control already had the library loaded, so nothing can be told")
    case .unclear(let reason): return failure("The control gave no answer. \(reason)")
    case .notLoaded: break
    }
    let integrity = system.systemIntegrity()
    switch system.probe(true) {
    case .notLoaded: return result(.passed, "The library was not loaded in either start. \(integrity)")
    case .loaded: return failure("The library that the environment named was loaded. \(integrity)")
    case .unclear(let reason): return failure("The start with the variable gave no answer. \(reason). \(integrity)")
    }
  }

  private func failure(_ seen: String) -> RowResult {
    bundle.certificate == nil ? result(.skipped, "For comparison, signed ad hoc: \(seen)") : result(.failed, seen)
  }

  private func result(_ outcome: RowOutcome, _ seen: String) -> RowResult {
    RowResult(row: .libraryInjection, outcome: outcome, seen: seen)
  }
}
