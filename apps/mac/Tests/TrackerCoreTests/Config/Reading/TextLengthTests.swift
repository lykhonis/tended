import Testing
import TrackerCore

/// Swift takes time that grows with the square of a run of combining marks to hash or compare a text. So every text of a
/// file is held against its longest length first.
@Suite struct TextLengthTests {
  @Test func aPathHasAtMost1024Scalars() {
    for path in ["/" + String(repeating: "a", count: 1023), "/" + Marks.alternating(1022)] {
      #expect(codes(file([ignored([path])])) == [])
      #expect(codes(file([ignored([path + "aa"])])) == [.invalidPath])
    }
  }

  @Test func aLongPathIsNeverADuplicate() {
    let paths = ["/" + Marks.alternating(1024), "/" + Marks.alternating(1024, swapped: true)]
    #expect(codes(file([ignored(paths)])) == [.invalidPath, .invalidPath])
    let clients = paths.enumerated().map { index, path in
      client("client-\(index)", folders: [ConfigFolder(path: path, projectID: nil)])
    }
    #expect(Config.validate(document(clients), current: Config.empty).map(\.code) == [.invalidPath, .invalidPath])
  }

  @Test func aLongNameIsNeverADuplicate() {
    let clients = [client("a", name: Marks.alternating(102)), client("b", name: Marks.alternating(102, swapped: true))]
    #expect(Config.validate(document(clients), current: Config.empty).map(\.code) == [.outOfRange, .outOfRange])
  }

  @Test func anIdentifierIsMadeOfTheAllowedLengthOfANameOnly() {
    #expect(Config.makeID(name: String(repeating: " ", count: 99) + "ab", taken: []) == "a")
  }

  /// Where the result is the same without the limit, only the time shows that it is missing: more than 5 seconds against
  /// some milliseconds.
  @Test(arguments: Place.allCases)
  func aLongRunOfMarksTakesNoTime(place: Place) {
    for marks in [Marks.alternating(120_000), Marks.blocks(120_000)] {
      var found: [ConfigIssueCode] = []
      let time = ContinuousClock().measure { found = place.codes(marks) }
      #expect(found == place.expected)
      #expect(time < .seconds(2))
    }
  }

  @Test func anIdentifierOfALongRunOfMarksTakesNoTime() {
    for marks in [Marks.alternating(120_000), Marks.blocks(120_000)] {
      let time = ContinuousClock().measure {
        #expect(Config.makeID(name: marks, taken: ["unnamed"]) == "unnamed-2")
      }
      #expect(time < .seconds(2))
    }
  }
}

/// Each place of a file or a document that can hold a text.
enum Place: CaseIterable, Sendable {
  case key, keyOfAClient, keyOfAFolder, version, setting, choice, boolean, rate, currency, clientID, clientName
  case projectID, projectName, folder, projectOfAFolder, ignoredFolder, host, sitePath, bundle, ignoredApp, excludedSite
  case documentID, documentName, documentCurrency, documentAgentCurrency, documentFolder, documentProjectOfAFolder

  var expected: [ConfigIssueCode] {
    switch self {
    case .key, .keyOfAClient, .keyOfAFolder: [.unknownKey]
    case .version, .setting, .boolean: [.wrongType]
    case .choice, .clientName, .projectName, .documentName: [.outOfRange]
    case .rate: [.invalidAmount]
    case .currency, .documentCurrency, .documentAgentCurrency: [.invalidCurrency]
    case .clientID, .projectID, .projectOfAFolder, .documentID, .documentProjectOfAFolder: [.invalidID]
    case .folder, .ignoredFolder, .documentFolder: [.invalidPath]
    case .host, .excludedSite: [.invalidHost]
    case .sitePath: [.invalidSitePath]
    case .bundle, .ignoredApp: [.invalidBundle]
    }
  }

  func codes(_ text: String) -> [ConfigIssueCode] {
    switch self {
    case .key: read([entry(text, "")])
    case .keyOfAClient: read([clients(first: [entry(text, "")])])
    case .keyOfAFolder: read([clients([list("folders", [entry(text, ""), entry("path", "/a")])])])
    case .version:
      TrackerCoreTests.codes(
        .map([ConfigTreeEntry(key: "version", keyMark: nil, value: scalar(text, quoted: false))], nil))
    case .setting: read([map("settings", [entry("idleAfterSeconds", text, quoted: false)])])
    case .choice: read([map("settings", [entry("roundingMode", text)])])
    case .boolean: read([clients([entry("archived", text, quoted: false)])])
    case .rate: read([clients([entry("rate", text), entry("currency", "EUR")])])
    case .currency: read([clients([entry("rate", "1"), entry("currency", text)])])
    case .clientID: read([list("clients", [entry("id", text), entry("name", "A")])])
    case .clientName: read([list("clients", [entry("id", "a"), entry("name", text)])])
    case .projectID: read([clients([list("projects", [entry("id", text), entry("name", "P")])])])
    case .projectName: read([clients([list("projects", [entry("id", "p"), entry("name", text)])])])
    case .folder: read([clients([list("folders", [entry("path", "/" + text)])])])
    case .projectOfAFolder: read([clients([list("folders", [entry("path", "/a"), entry("project", text)])])])
    case .ignoredFolder: read([ignored(["/" + text])])
    case .host: read([list("ignoredSites", [entry("host", text)])])
    case .sitePath: read([list("ignoredSites", [entry("host", "a"), entry("path", "/" + text)])])
    case .bundle: read([clients([list("apps", [entry("bundle", text)])])])
    case .ignoredApp: read([texts("ignoredApps", [text])])
    case .excludedSite:
      read([ConfigTreeEntry(key: "capture", keyMark: nil, value: .map([texts("excludedSites", [text])], nil))])
    case .documentID: validate(client(text, name: "A"))
    case .documentName: validate(client("a", name: text))
    case .documentCurrency: validate(client("a", terms(amount(1, text))))
    case .documentAgentCurrency: validate(client("a", terms(amount(1), agentRate: amount(1, text))))
    case .documentFolder: validate(client("a", folders: [ConfigFolder(path: "/" + text, projectID: nil)]))
    case .documentProjectOfAFolder: validate(client("a", folders: [ConfigFolder(path: "/a", projectID: text)]))
    }
  }

  private func read(_ entries: [ConfigTreeEntry]) -> [ConfigIssueCode] {
    TrackerCoreTests.codes(file(entries))
  }

  private func validate(_ client: ConfigClient) -> [ConfigIssueCode] {
    Config.validate(document([client]), current: document([TrackerCoreTests.client("a")])).map(\.code)
      .filter { $0 != .removedID }
  }

  private func clients(first: [ConfigTreeEntry] = [], _ entries: [ConfigTreeEntry] = []) -> ConfigTreeEntry {
    list("clients", first + [entry("id", "a"), entry("name", "A")] + entries)
  }
}

private func scalar(_ text: String, quoted: Bool = true) -> ConfigTree {
  .scalar(text, quoted: quoted, nil)
}

private func entry(_ key: String, _ text: String, quoted: Bool = true) -> ConfigTreeEntry {
  ConfigTreeEntry(key: key, keyMark: nil, value: scalar(text, quoted: quoted))
}

private func map(_ key: String, _ entries: [ConfigTreeEntry]) -> ConfigTreeEntry {
  ConfigTreeEntry(key: key, keyMark: nil, value: .map(entries, nil))
}

/// A list of one map.
private func list(_ key: String, _ entries: [ConfigTreeEntry]) -> ConfigTreeEntry {
  ConfigTreeEntry(key: key, keyMark: nil, value: .list([.map(entries, nil)], nil))
}

private func ignored(_ paths: [String]) -> ConfigTreeEntry {
  texts("ignoredFolders", paths)
}

private func texts(_ key: String, _ items: [String]) -> ConfigTreeEntry {
  ConfigTreeEntry(key: key, keyMark: nil, value: .list(items.map { scalar($0) }, nil))
}

private func file(_ entries: [ConfigTreeEntry]) -> ConfigTree {
  .map([entry("version", "1", quoted: false)] + entries, nil)
}

private func codes(_ tree: ConfigTree) -> [ConfigIssueCode] {
  readIssues(tree).map(\.code)
}
