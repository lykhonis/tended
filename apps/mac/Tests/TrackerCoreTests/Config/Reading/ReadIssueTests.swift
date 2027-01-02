import Testing

@testable import TrackerCore

/// One wrong value in an otherwise valid file, and the one issue it gives.
struct WrongFile: Sendable, CustomTestStringConvertible {
  let name: String
  let text: String
  let code: ConfigIssueCode
  let line: Int
  let column: Int
  let path: String

  var testDescription: String { name }

  init(_ name: String, _ text: String, _ code: ConfigIssueCode, _ line: Int, _ column: Int, _ path: String) {
    self.name = name
    self.text = text
    self.code = code
    self.line = line
    self.column = column
    self.path = path
  }

  /// A setting on line 3.
  static func setting(_ line: String, _ code: ConfigIssueCode, column: Int? = nil) -> WrongFile {
    let key = String(line.prefix { $0 != ":" })
    return WrongFile(
      line, "version: 1\nsettings:\n  \(line)", code, 3, column ?? key.count + 5, "/settings/\(key)")
  }

  /// A line of a client, which has an id and a name, on line 5.
  static func client(_ line: String, _ code: ConfigIssueCode, column: Int? = nil, at key: String? = nil) -> WrongFile {
    let written = String(line.prefix { $0 != ":" })
    return WrongFile(
      line, "version: 1\nclients:\n  - id: client-a\n    name: Client A\n    \(line)", code, 5,
      column ?? written.count + 7, "/clients/client-a/\(key ?? written)")
  }

  /// An ignored folder on line 3.
  static func ignored(_ path: String) -> WrongFile {
    WrongFile(
      "the folder \(path)", "version: 1\nignoredFolders:\n  - \(path)", .invalidPath, 3, 5, "/ignoredFolders/0")
  }
}

@Suite struct ReadIssueTests {
  @Test(arguments: [
    WrongFile("a list as the file", "- version: 1", .wrongType, 1, 1, ""),
    WrongFile("a scalar as the file", "version", .wrongType, 1, 1, ""),
    WrongFile("no version", "settings:\n  idleAfterSeconds: 240", .missingKey, 1, 1, "/version"),
    WrongFile("version 2", "version: 2", .unsupportedVersion, 1, 10, "/version"),
    WrongFile("version 0", "version: 0", .unsupportedVersion, 1, 10, "/version"),
    WrongFile(
      "a version past every integer", "version: 99999999999999999999", .unsupportedVersion, 1, 10, "/version"),
    WrongFile("version 2 with keys of its own", "version: 2\nrates:\n  a: 1", .unsupportedVersion, 1, 10, "/version"),
    WrongFile("a quoted version", "version: \"1\"", .wrongType, 1, 10, "/version"),
    WrongFile("an unknown key", "version: 1\nclient: x", .unknownKey, 2, 1, "/client"),
    WrongFile("a merge key", "version: 1\n<<: x", .unknownKey, 2, 1, "/<<"),
    WrongFile("settings as text", "version: 1\nsettings: none", .wrongType, 2, 11, "/settings"),
    WrongFile("settings left empty", "version: 1\nsettings:", .wrongType, 2, 10, "/settings"),
    WrongFile("clients as a map", "version: 1\nclients:\n  id: a", .wrongType, 3, 3, "/clients"),
    WrongFile("a client as text", "version: 1\nclients:\n  - client-a", .wrongType, 3, 5, "/clients/0"),
  ])
  func aWrongFileIsAnIssue(file: WrongFile) throws {
    try expectOneIssue(file)
  }

  @Test(arguments: [
    WrongFile.setting("idleAfter: 240", .unknownKey, column: 3),
    .setting("idleAfterSeconds: 119", .outOfRange),
    .setting("idleAfterSeconds: 3601", .outOfRange),
    .setting("idleAfterSeconds: 99999999999999999999999", .outOfRange),
    .setting("idleAfterSeconds: \"240\"", .wrongType),
    .setting("idleAfterSeconds: 240.0", .wrongType),
    .setting("idleAfterSeconds: 2e2", .wrongType),
    .setting("idleAfterSeconds: 0xF0", .wrongType),
    .setting("idleAfterSeconds: +240", .wrongType),
    .setting("idleAfterSeconds: -240", .wrongType),
    .setting("idleAfterSeconds: 2_40", .wrongType),
    .setting("idleAfterSeconds: ٢٤٠", .wrongType),
    .setting("idleAfterSeconds:", .wrongType, column: 20),
    .setting("roundingStepMinutes: 0", .outOfRange),
    .setting("roundingMode: down", .outOfRange),
    .setting("roundingMode: Up", .outOfRange),
    .setting("roundingMode:", .outOfRange, column: 16),
  ])
  func aWrongSettingIsAnIssue(file: WrongFile) throws {
    try expectOneIssue(file)
  }

  @Test(arguments: [
    WrongFile.client("agentBilled: yes", .wrongType),
    .client("agentBilled: \"true\"", .wrongType),
    .client("agentBilled: True", .wrongType),
    .client("agentBilled: 1", .wrongType),
    .client("archived: no", .wrongType),
    .client("agentGrouping: together", .outOfRange),
    .client("attendedWaitLimitSeconds: 7201", .outOfRange),
    .client("rate: 100", .currencyMissing, at: "currency"),
    .client("currency: EUR", .missingKey, at: "rate"),
    .client("projects: website", .wrongType),
    .client("Rate: 100", .unknownKey, column: 5),
  ])
  func aWrongValueOfAClientIsAnIssue(file: WrongFile) throws {
    try expectOneIssue(file)
  }

  @Test(arguments: [
    "100.12345", "\"100.12345\"", "-100", "+100", "1e2", "1,000", "100,50", "100.", ".5", "", "\" 100\"", "NaN",
    "Infinity",
    "0x64", "1_000", "\"100 EUR\"", "١٠٠", "12345678901234567890123456789012345",
  ])
  func aWrongRateIsAnIssue(rate: String) throws {
    for key in ["rate", "agentRate"] {
      let others = key == "rate" ? "" : "    rate: 100\n"
      try expectOneIssue(
        WrongFile(
          rate,
          "version: 1\nclients:\n  - id: client-a\n    name: Client A\n    currency: EUR\n\(others)    \(key): \(rate)",
          .invalidAmount, key == "rate" ? 6 : 7, key.count + 7, "/clients/client-a/\(key)"))
    }
  }

  @Test(arguments: ["ABC", "eur", "EURO", "EU", "\"\"", "€", "\u{212A}RW"])
  func aWrongCurrencyIsAnIssue(currency: String) throws {
    try expectOneIssue(
      WrongFile(
        currency,
        "version: 1\nclients:\n  - id: client-a\n    name: Client A\n    rate: 100\n    currency: \(currency)",
        .invalidCurrency, 6, 15, "/clients/client-a/currency"))
  }

  @Test(arguments: [
    "Client-A", "client_a", "client a", "-client", "client-", "client--a", "\"\"", "é", "\"client-a \"",
    String(repeating: "a", count: 65),
  ])
  func aWrongIdentifierIsAnIssue(id: String) throws {
    try expectOneIssue(
      WrongFile(
        id, "version: 1\nclients:\n  - id: \(id)\n    name: Client A", .invalidID, 3, 9, "/clients/0/id"))
    try expectOneIssue(
      WrongFile(
        id,
        "version: 1\nclients:\n  - id: client-a\n    name: Client A\n    projects:\n      - id: \(id)\n        name: Site",
        .invalidID, 6, 13, "/clients/client-a/projects/0/id"))
  }

  @Test(arguments: ["\n", "\r\n"])
  func anIdentifierThatEndsWithALineBreakIsAnIssue(lineBreak: String) {
    let tree = Config.write(document([client("client-a" + lineBreak, name: "Client A")]))
    #expect(readIssues(tree).map(\.code) == [.invalidID])
  }

  @Test(arguments: ["\"\"", String(repeating: "a", count: 101), String(repeating: "👩‍💻", count: 34)])
  func aWrongNameIsAnIssue(name: String) throws {
    try expectOneIssue(
      WrongFile(
        name, "version: 1\nclients:\n  - id: client-a\n    name: \(name)", .outOfRange, 4, 11, "/clients/client-a/name")
    )
  }

  @Test(arguments: [
    "\"\"", "/", "//", "work", "~/work", "./work", "/work/", "/work//a", "/work/./a", "/work/../a", "/work/..",
    "/work/.",
    "/..", "/.", "\" /work\"", "C:/work",
  ])
  func aWrongPathIsAnIssue(path: String) throws {
    try expectOneIssue(.ignored(path))
    try expectOneIssue(
      WrongFile(
        path, "version: 1\nclients:\n  - id: client-a\n    name: Client A\n    folders:\n      - path: \(path)",
        .invalidPath,
        6, 15, "/clients/client-a/folders/0/path"))
    try expectOneIssue(
      WrongFile(
        path, "version: 1\nsharedFolders:\n  - path: \(path)", .invalidPath, 3, 11, "/sharedFolders/0/path"))
  }

  @Test(arguments: [
    WrongFile(
      "a client without an id", "version: 1\nclients:\n  - name: Client A", .missingKey, 3, 5, "/clients/0/id"),
    WrongFile(
      "a client without a name", "version: 1\nclients:\n  - id: client-a", .missingKey, 3, 5, "/clients/client-a/name"),
    WrongFile(
      "a client's id twice", "version: 1\nclients:\n  - id: a\n    name: A\n  - id: a\n    name: B", .duplicateID, 5, 9,
      "/clients/a/id"),
    WrongFile(
      "a client's name twice", "version: 1\nclients:\n  - id: a\n    name: A\n  - id: b\n    name: A", .duplicateName,
      6, 11,
      "/clients/b/name"),
    WrongFile(
      "a folder without a path",
      "version: 1\nclients:\n  - id: a\n    name: A\n    projects:\n      - id: p\n        name: P\n"
        + "    folders:\n      - project: p", .missingKey, 9, 9, "/clients/a/folders/0/path"),
    WrongFile(
      "a project's id twice",
      "version: 1\nclients:\n  - id: a\n    name: A\n    projects:\n      - id: p\n        name: P\n      - id: p\n        name: Q",
      .duplicateID, 8, 13, "/clients/a/projects/p/id"),
    WrongFile(
      "a project's name twice",
      "version: 1\nclients:\n  - id: a\n    name: A\n    projects:\n      - id: p\n        name: P\n      - id: q\n        name: P",
      .duplicateName, 9, 15, "/clients/a/projects/q/name"),
    WrongFile(
      "a project of another client",
      "version: 1\nclients:\n  - id: a\n    name: A\n    projects:\n      - id: p\n        name: P\n  - id: b\n    name: B\n"
        + "    folders:\n      - path: /work\n        project: p",
      .unknownProject, 12, 18, "/clients/b/folders/~1work/project"),
    WrongFile(
      "a project id of the wrong form",
      "version: 1\nclients:\n  - id: b\n    name: B\n    folders:\n      - path: /work\n        project: P",
      .invalidID, 7, 18, "/clients/b/folders/~1work/project"),
    WrongFile(
      "a folder of two clients",
      "version: 1\nclients:\n  - id: a\n    name: A\n    folders:\n      - path: /work\n  - id: b\n    name: B\n"
        + "    folders:\n      - path: /work",
      .duplicatePath, 10, 15, "/clients/b/folders/~1work/path"),
    WrongFile(
      "a folder of a client that is ignored",
      "version: 1\nclients:\n  - id: a\n    name: A\n    folders:\n      - path: /work\nignoredFolders:\n  - /work",
      .duplicatePath, 8, 5, "/ignoredFolders/~1work"),
    WrongFile(
      "an ignored folder that is a client's further down",
      "version: 1\nignoredFolders:\n  - /work\nclients:\n  - id: a\n    name: A\n    folders:\n      - path: /work",
      .duplicatePath, 8, 15, "/clients/a/folders/~1work/path"),
    WrongFile(
      "a path in two forms of one letter",
      "version: 1\nignoredFolders:\n  - /caf\u{E9}\n  - /cafe\u{301}", .duplicatePath, 4, 5,
      "/ignoredFolders/~1cafe\u{301}"),
  ])
  func aWrongListIsAnIssue(file: WrongFile) throws {
    try expectOneIssue(file)
  }

  @Test(arguments: [
    WrongFile("shared folders as text", "version: 1\nsharedFolders: /work", .wrongType, 2, 16, "/sharedFolders"),
    WrongFile(
      "a shared folder as text", "version: 1\nsharedFolders:\n  - /work", .wrongType, 3, 5, "/sharedFolders/0"),
    WrongFile(
      "a shared folder with a project", "version: 1\nsharedFolders:\n  - path: /work\n    project: p", .unknownKey, 4,
      5, "/sharedFolders/~1work/project"),
    WrongFile(
      "a folder of a client that is shared",
      "version: 1\nclients:\n  - id: a\n    name: A\n    folders:\n      - path: /work\nsharedFolders:\n"
        + "  - path: /work", .duplicatePath, 8, 11, "/sharedFolders/~1work/path"),
    WrongFile(
      "a shared folder that is a client's further down",
      "version: 1\nsharedFolders:\n  - path: /work\nclients:\n  - id: a\n    name: A\n    folders:\n"
        + "      - path: /work", .duplicatePath, 8, 15, "/clients/a/folders/~1work/path"),
    WrongFile(
      "an ignored folder that is shared",
      "version: 1\nignoredFolders:\n  - /work\nsharedFolders:\n  - path: /work", .duplicatePath, 5, 11,
      "/sharedFolders/~1work/path"),
    WrongFile(
      "a shared folder twice", "version: 1\nsharedFolders:\n  - path: /work\n  - path: /Work", .duplicatePath, 4, 11,
      "/sharedFolders/~1Work/path"),
  ])
  func aWrongSharedFolderIsAnIssue(file: WrongFile) throws {
    try expectOneIssue(file)
  }

  private static let oneClient = "version: 1\nclients:\n  - id: a\n    name: A\n"

  @Test(arguments: [
    "\"\"", "Code.example", "https://code.example", "code.example:443", "code.example/a", "code_example",
    "b\u{FC}cher.example", "\"code.example \"", ".", ".example", "code.example.", "code..example", "\"::1\"",
    "\"*.example\"",
    String(repeating: "a", count: 254),
  ])
  func aWrongHostIsAnIssue(host: String) throws {
    try expectOneIssue(
      WrongFile(
        host, "\(Self.oneClient)    sites:\n      - host: \(host)", .invalidHost, 6, 15, "/clients/a/sites/0/host"))
    try expectOneIssue(
      WrongFile(
        host, "version: 1\nignoredSites:\n  - host: \(host)", .invalidHost, 3, 11, "/ignoredSites/0/host"))
    try expectOneIssue(
      WrongFile(
        host, "version: 1\ncapture:\n  excludedSites:\n    - \(host)", .invalidHost, 4, 7, "/capture/excludedSites/0"
      ))
  }

  @Test(arguments: [
    "\"\"", "/", "//", "client-a", "/client-a/", "/a?b", "\"/a#b\"", "https://code.example/a", "\"/a\u{202E}b\"",
    "/" + String(repeating: "a", count: 1024),
  ])
  func aWrongPathOfASiteIsAnIssue(path: String) throws {
    try expectOneIssue(
      WrongFile(
        path, "version: 1\nignoredSites:\n  - host: code.example\n    path: \(path)", .invalidSitePath, 4, 11,
        "/ignoredSites/code.example/path"))
  }

  @Test(arguments: [
    "\"\"", "com.example/game", "com.example game", "com_example", "com.\u{E9}xample", "com.example.*",
    "com.example.", ".com.example", "com..example", ".",
    String(repeating: "a", count: 256),
  ])
  func aWrongBundleIsAnIssue(bundle: String) throws {
    try expectOneIssue(
      WrongFile(
        bundle, "\(Self.oneClient)    apps:\n      - bundle: \(bundle)", .invalidBundle, 6, 17,
        "/clients/a/apps/0/bundle"))
    try expectOneIssue(
      WrongFile(bundle, "version: 1\nignoredApps:\n  - \(bundle)", .invalidBundle, 3, 5, "/ignoredApps/0"))
    try expectOneIssue(
      WrongFile(
        bundle, "version: 1\ncapture:\n  excludedApps:\n    - \(bundle)", .invalidBundle, 4, 7,
        "/capture/excludedApps/0"))
  }

  @Test(arguments: [
    WrongFile(
      "a site without a host", "version: 1\nignoredSites:\n  - port: 443", .missingKey, 3, 5, "/ignoredSites/0/host"),
    WrongFile(
      "a port below the range", "version: 1\nignoredSites:\n  - host: x.example\n    port: 0", .outOfRange, 4, 11,
      "/ignoredSites/x.example/port"),
    WrongFile(
      "a port above the range", "version: 1\nignoredSites:\n  - host: x.example\n    port: 65536", .outOfRange, 4, 11,
      "/ignoredSites/x.example/port"),
    WrongFile(
      "a port in quotes", "version: 1\nignoredSites:\n  - host: x.example\n    port: \"443\"", .wrongType, 4, 11,
      "/ignoredSites/x.example/port"),
    WrongFile(
      "an ignored site with a project", "version: 1\nignoredSites:\n  - host: x.example\n    project: p", .unknownKey,
      4, 5, "/ignoredSites/x.example/project"),
    WrongFile(
      "a site with a project of no client",
      "\(oneClient)    sites:\n      - host: x.example\n        port: 443\n        path: /p\n        project: p",
      .unknownProject, 9, 18, "/clients/a/sites/x.example:443~1p/project"),
    WrongFile(
      "an app with a project of no client",
      "\(oneClient)    apps:\n      - bundle: com.example.x\n        project: p", .unknownProject, 7, 18,
      "/clients/a/apps/com.example.x/project"),
    WrongFile(
      "a site twice in one client", "\(oneClient)    sites:\n      - host: x.example\n      - host: x.example",
      .duplicateSite, 7, 15, "/clients/a/sites/x.example/host"),
    WrongFile(
      "an ignored site that is a client's further down",
      "version: 1\nignoredSites:\n  - host: x.example\nclients:\n  - id: a\n    name: A\n    sites:\n"
        + "      - host: x.example", .duplicateSite, 8, 15, "/clients/a/sites/x.example/host"),
    WrongFile(
      "an app that is ignored in another letter case",
      "\(oneClient)    apps:\n      - bundle: com.example.x\nignoredApps:\n  - com.Example.X", .duplicateApp, 8, 5,
      "/ignoredApps/com.Example.X"),
    WrongFile(
      "a switch as text", "version: 1\ncapture:\n  windows: yes", .wrongType, 3, 12, "/capture/windows"),
    WrongFile("capture left empty", "version: 1\ncapture:", .wrongType, 2, 9, "/capture"),
    WrongFile(
      "an unknown key of capture", "version: 1\ncapture:\n  titles: true", .unknownKey, 3, 3, "/capture/titles"),
    WrongFile(
      "an app excluded twice",
      "version: 1\ncapture:\n  excludedApps:\n    - com.example.x\n    - com.Example.X", .duplicateApp, 5, 7,
      "/capture/excludedApps/com.Example.X"),
    WrongFile(
      "a site excluded twice", "version: 1\ncapture:\n  excludedSites:\n    - x.example\n    - x.example",
      .duplicateSite, 5, 7, "/capture/excludedSites/x.example"),
  ])
  func aWrongRuleOrCaptureValueIsAnIssue(file: WrongFile) throws {
    try expectOneIssue(file)
  }

  @Test func aSiteWithAWrongPartIsNoDuplicate() throws {
    let tree = try SampleYAML.tree(
      "version: 1\nignoredSites:\n  - host: x.example\n  - host: x.example\n    port: 0\n  - host: x.example\n    path: a"
    )
    #expect(readIssues(tree).map(\.code) == [.outOfRange, .invalidSitePath])
  }

  @Test(arguments: [("/Users/example/Work", "/users/example/work"), ("/straße", "/STRASSE"), ("/É", "/e\u{301}")])
  func pathsThatDifferOnlyInLetterCaseAreOneFolder(first: String, second: String) throws {
    try expectOneIssue(
      WrongFile(
        second, "version: 1\nignoredFolders:\n  - \(first)\n  - \(second)", .duplicatePath, 4, 5,
        Config.path(["ignoredFolders", second])))
  }

  @Test func anAgentRateAloneLacksBothARateAndACurrency() throws {
    let tree = try SampleYAML.tree(
      "version: 1\nclients:\n  - id: client-a\n    name: Client A\n    agentRate: 100")
    let issues = readIssues(tree)
    #expect(issues.map(\.code) == [.currencyMissing, .missingKey])
    #expect(issues.map(\.path) == ["/clients/client-a/currency", "/clients/client-a/rate"])
    #expect(issues.allSatisfy { $0.mark == SourceMark(line: 5, column: 16) })
  }

  @Test func everyIssueIsReportedInTheOrderOfTheFile() throws {
    let tree = try SampleYAML.tree(
      """
      ignoredFolders:
        - work
      version: 1
      clients:
        - name: ""
          id: client-a
          agentBilled: yes
      setting: 1
      """)
    #expect(readIssues(tree).map(\.code) == [.invalidPath, .outOfRange, .wrongType, .unknownKey])
    #expect(readIssues(tree).map(\.mark?.line) == [2, 5, 7, 8])
  }

  @Test func theDetailSaysWhatIsAllowed() throws {
    let range = try SampleYAML.tree("version: 1\nsettings:\n  idleAfterSeconds: 119")
    #expect(readIssues(range).map(\.detail) == ["Must be a whole number from 120 to 3600, without quotes."])
    let key = try SampleYAML.tree("version: 1\nsetting: 1")
    #expect(
      readIssues(key).map(\.detail) == [
        "Not a key of this map. Allowed: version, settings, clients, ignoredFolders, sharedFolders, "
          + "ignoredSites, ignoredApps, capture."
      ])
  }

  private func expectOneIssue(_ file: WrongFile, sourceLocation: SourceLocation = #_sourceLocation) throws {
    let issues = readIssues(try SampleYAML.tree(file.text))
    #expect(
      issues.map { Found(code: $0.code, line: $0.mark?.line, column: $0.mark?.column, path: $0.path) }
        == [Found(code: file.code, line: file.line, column: file.column, path: file.path)],
      sourceLocation: sourceLocation)
    #expect(issues.allSatisfy { $0.detail.hasSuffix(".") }, sourceLocation: sourceLocation)
  }

  private struct Found: Equatable {
    let code: ConfigIssueCode
    let line: Int?
    let column: Int?
    let path: String
  }
}
