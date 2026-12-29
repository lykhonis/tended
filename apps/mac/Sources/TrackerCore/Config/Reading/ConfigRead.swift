extension Config {
  /// Reads the tree of a file by every rule. `current` is the configuration in force; an identifier it has and the new
  /// document lacks is `removedID`.
  public static func read(_ tree: ConfigTree, current: ConfigDocument) -> ConfigReadResult {
    let (document, issues) = check(tree, current: current)
    guard let document, issues.isEmpty else { return .issues(ConfigIssue.reported(issues)) }
    return .document(document)
  }

  /// Checks a document that comes from no file by the same rules. Empty: it can be accepted.
  public static func validate(_ document: ConfigDocument, current: ConfigDocument) -> [ConfigIssue] {
    let currencies = document.clients.compactMap { otherCurrency(of: $0) }
    return ConfigIssue.reported(currencies + check(write(document), current: current).issues)
  }

  /// A document that comes with issues must not be used.
  private static func check(
    _ tree: ConfigTree, current: ConfigDocument
  ) -> (document: ConfigDocument?, issues: [FoundIssue]) {
    let aliases = ConfigAliases(in: tree).issues
    guard aliases.isEmpty else { return (nil, aliases) }
    var reader = ConfigReader(current: current)
    let document = reader.document(tree)
    return (document, reader.issues)
  }

  /// The file has one currency for both rates of a client, so writing would lose that of the agent rate. By Unicode
  /// scalar, because a text can equal a currency's code and have other scalars.
  private static func otherCurrency(of client: ConfigClient) -> FoundIssue? {
    guard let rate = client.terms.rate, let agentRate = client.terms.agentRate,
      !rate.currency.unicodeScalars.elementsEqual(agentRate.currency.unicodeScalars)
    else { return nil }
    return FoundIssue(
      code: .invalidCurrency,
      place: [ConfigFields.clients.name, client.id, ConfigFields.Terms.currency.field.key.name], mark: nil,
      detail: "Both rates of a client must have the same currency.")
  }
}
