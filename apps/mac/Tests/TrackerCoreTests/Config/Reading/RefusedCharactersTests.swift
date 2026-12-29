import Foundation
import Testing
import TrackerCore

/// Control characters and characters that change the direction of text can make a name or a path look like another.
@Suite struct RefusedCharactersTests {
  static let refused: [Unicode.Scalar] = [
    "\0", "\u{7}", "\t", "\n", "\r", "\u{1B}", "\u{1F}", "\u{7F}", "\u{85}", "\u{AD}", "\u{200B}", "\u{FEFF}", "\u{9F}",
    "\u{61C}", "\u{200E}",
    "\u{200F}", "\u{2028}", "\u{2029}", "\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}", "\u{2066}",
    "\u{2067}", "\u{2068}", "\u{2069}",
  ]

  @Test(arguments: refused)
  func aNameHoldsNone(scalar: Unicode.Scalar) {
    for name in ["a\(scalar)b", "\(scalar)", "a\(scalar)"] {
      #expect(found(document([client("a", name: name)])) == [Found(code: .outOfRange, path: "/clients/a/name")])
      let project = ConfigProject(id: "p", name: name, archived: false)
      #expect(
        found(document([client("a", projects: [project])]))
          == [Found(code: .outOfRange, path: "/clients/a/projects/p/name")])
    }
  }

  @Test(arguments: refused)
  func aFolderPathHoldsNone(scalar: Unicode.Scalar) {
    for path in ["/a\(scalar)b", "/\(scalar)/b", "/a\(scalar)"] {
      #expect(found(document(ignoredFolders: [path])) == [Found(code: .invalidPath, path: "/ignoredFolders/0")])
      let folder = ConfigFolder(path: path, projectID: nil)
      #expect(
        found(document([client("a", folders: [folder])]))
          == [Found(code: .invalidPath, path: "/clients/a/folders/0/path")])
    }
  }

  /// Foundation drops one at the beginning when it makes an `NSString` of a text.
  @Test func aByteOrderMarkAtTheBeginningIsSeenInEveryText() {
    let mark = "\u{FEFF}"
    func codes(_ lines: [(String, String, Bool)]) -> [ConfigIssueCode] {
      let entries = lines.map { ConfigTreeEntry(key: $0, keyMark: nil, value: .scalar($1, quoted: $2, nil)) }
      let version = ConfigTreeEntry(key: "version", keyMark: nil, value: .scalar("1", quoted: false, nil))
      let clients = ConfigTreeEntry(key: "clients", keyMark: nil, value: .list([.map(entries, nil)], nil))
      return readIssues(.map([version, clients], nil)).map(\.code)
    }
    let client = [("id", "a", true), ("name", "A", true)]
    #expect(codes([("id", mark + "a", true), ("name", "A", true)]) == [.invalidID])
    #expect(codes([("id", "a", true), ("name", mark + "A", true)]) == [.outOfRange])
    #expect(codes(client + [("rate", mark + "100", true), ("currency", "EUR", true)]) == [.invalidAmount])
    #expect(codes(client + [("rate", "100", true), ("currency", mark + "EUR", true)]) == [.invalidCurrency])
    #expect(codes(client + [("roundingStepMinutes", mark + "6", false)]) == [.wrongType])
    #expect(found(document(ignoredFolders: [mark + "/a"])) == [Found(code: .invalidPath, path: "/ignoredFolders/0")])
  }

  @Test(arguments: refused)
  func thePathOfAnIssueShowsItsCode(scalar: Unicode.Scalar) {
    #expect(issuePaths(key: "a\(scalar)b") == [String(format: "/a\\u%04Xb", scalar.value)])
  }

  @Test func aWrittenCodeIsNotTakenForTheCharacter() {
    #expect(issuePaths(key: #"a\u000Ab"#) == [#"/a\\u000Ab"#])
    #expect(issuePaths(key: "a\nb") == [#"/a\u000Ab"#])
    #expect(issuePaths(key: #"\\"#) == [#"/\\\\"#])
  }

  @Test func thePathOfAnIssueShowsATagAsItsCode() {
    #expect(issuePaths(key: "a\u{E0000}\u{E0041}\u{E007F}") == [#"/a\U000E0000\U000E0041\U000E007F"#])
  }

  @Test(arguments: [
    "zero\u{200D}width", "non\u{200C}joiner", "עברית", "عربي", "no\u{A0}break", "👩‍💻", "\u{2027}\u{202F}",
    "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}",
  ])
  func otherCharactersAreAllowed(text: String) {
    #expect(found(document([client("a", name: text)], ignoredFolders: ["/" + text])) == [])
  }

  private func issuePaths(key: String) -> [String] {
    let tree = ConfigTree.map(
      [
        ConfigTreeEntry(key: "version", keyMark: nil, value: .scalar("1", quoted: false, nil)),
        ConfigTreeEntry(key: key, keyMark: nil, value: .scalar("1", quoted: false, nil)),
      ], nil)
    return readIssues(tree).map(\.path)
  }

  private struct Found: Equatable {
    let code: ConfigIssueCode
    let path: String
  }

  private func found(_ document: ConfigDocument) -> [Found] {
    Config.validate(document, current: Config.empty).map { Found(code: $0.code, path: $0.path) }
  }
}
