import Foundation
import Testing

@testable import TrackerCore

@Suite struct GuideTests {
  private let paths = ConfigPaths(
    config: "/Users/example/.config/sample/config.yaml", schema: "/Users/example/.config/sample/config.schema.json",
    status: "/Users/example/.config/sample/status.yaml", guide: "/Users/example/.config/sample/README.md")
  private var guide: String { Config.guide(paths: paths, productName: "Sample") }

  @Test func itNamesTheProductAndTheFourFiles() {
    #expect(guide.hasPrefix("# Sample configuration\n"))
    for path in [paths.config, paths.schema, paths.status, paths.guide] {
      #expect(guide.contains("`\(path)`"))
    }
  }

  private static let sentences: [String] = [
    "Reading this folder sends client names, rates, folder paths, and site and app rules to the model provider of the "
      + "agent that reads it.",
    "The names of excluded apps and sites are in this file and in every earlier version that the app keeps. Whoever "
      + "reads the file reads them. An agent that reads it sends them to its model provider.",
    "The app tells the owner of each edit that switches a source on or stops excluding an app or site.",
    "`com.apple.Passwords` and `com.apple.keychainaccess`, the password apps of macOS, are always excluded",
    "The app writes the other three files",
    "Corrections and tracked time are not in this folder and cannot be changed here.",
    "`fileSHA256`",
    "the app is not running, cannot read its data, or `config.yaml` is a link. "
      + "Tell the owner that the edit applies from the day the app next reads it |",
    "| Your hash, `state` is `current`, `fileInForce` is `true` | Accepted and in force |",
    "| Your hash, `state` is `current`, `fileInForce` is `false` | Not in force. ",
    "When `state` is `current` and `fileInForce` is `false`, ",
    "After an edit of comments or order alone, `changes` and `appliesFrom` stay those of the last version that changed a value",
    "```sh\nshasum -a 256 < '/Users/example/.config/sample/config.yaml'\n```",
    "Correct them only when the owner asks for it",
    "no line breaks and no other control, direction or invisible characters",
    "differ only in letter case",
    "| `path` | an absolute path of at most 1024 characters, ",
    "A valid edit applies at once and from today.",
    "Never change or remove the `id` of a client or project",
    "`archived: true`",
    "Make all changes of one request in one save.",
    "Put the earlier text back only after a refused edit. When an accepted edit was wrong, tell the owner to undo it in "
      + "the app.",
    "a backslash is doubled, and a character that nobody sees is shown as its code, such as `\\u200B`.",
    "In a `path`, `~1` stands for `/` and `~0` for `~`.",
    "`sharedFolders` lists the folders that more than one client uses: work in them has no client unless a pin or an "
      + "assignment gives it one, so never give such a folder to one client to make its time count.",
  ]

  @Test(arguments: sentences)
  func itSays(sentence: String) {
    #expect(guide.contains(sentence))
  }

  @Test func theCommandReadsThePathAsItIs() throws {
    let path = "/tmp/it's $HOME `id` \"x\" \\ ```\n\n# line/config.yaml"
    let text = guide(config: path)
    let fence = "````"
    let command = try #require(text.components(separatedBy: "\n\(fence)sh\n").dropFirst().first)
      .components(separatedBy: "\n\(fence)\n").first
    let quoted = path.replacing("'", with: "'\\''")
    #expect(command == "shasum -a 256 < '\(quoted)'")
    #expect(!text.contains("\"\(path)\""))
  }

  /// Outside the block with the command, a path is on one line and inside its marks.
  @Test func aPathDoesNotBreakTheMarkdown() {
    let text = guide(config: "/tmp/a`b``c|d\ne\u{202E}/config.yaml")
    #expect(text.contains("\n- ```/tmp/a`b``c|d\\u000Ae\\u202E/config.yaml```: "))
    #expect(guide(config: "/tmp/`").contains("\n- `` /tmp/` ``: "))
  }

  @Test func itSaysWhatAnAgentDoesAtAConflict() throws {
    let section = try #require(
      guide.components(separatedBy: "\n## ").first { $0.hasPrefix("When `state` is `conflict`") })
    #expect(section.contains("The app holds a change of its own that the file does not have yet"))
    #expect(section.contains("Nothing in the file is accepted until the owner has chosen in the app"))
    #expect(section.contains("Stop editing `config.yaml` and tell the owner"))
  }

  /// Each table of keys against the table the reader uses.
  @Test func itListsEveryKeyWithItsRangeAndDefault() throws {
    let tables = [
      ("### Top level", keys(ConfigFields.file)),
      ("### Under `settings`", ConfigFields.Settings.all.map(\.key)),
      ("### In each item of `clients`", ConfigFields.Client.keys),
      ("### In each item of `projects`", ConfigFields.Project.keys),
      ("### In each item of `folders`", ConfigFields.Folder.all.map(\.key)),
      ("### In each item of `sites`", ConfigFields.Site.keys),
      ("### In each item of `apps`", ConfigFields.App.all.map(\.key)),
      ("### Under `capture`", ConfigFields.Capture.keys),
    ]
    for (heading, keys) in tables {
      let section = try #require(guide.components(separatedBy: heading + "\n").dropFirst().first)
      let table = section.drop { $0 == "\n" }.components(separatedBy: "\n\n").first ?? ""
      let rows = table.split(separator: "\n").dropFirst(2).map { row in
        row.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
      }
      #expect(rows.map(\.first) == keys.map { "`\($0.name)`" }, "\(heading)")
      for (row, key) in zip(rows, keys) {
        try #require(row.count == 4, "\(heading) \(key.name)")
        #expect(row[2] == (key.isRequired ? "required" : key.defaultText.map { "`\($0)`" } ?? "none"))
        #expect(!row[3].isEmpty)
      }
    }
    #expect(guide.contains("| `idleAfterSeconds` | a whole number from 120 to 3600, without quotes | `180` |"))
    #expect(
      guide.contains("| `attendedWaitLimitSeconds` | a whole number from 0 to 7200, without quotes | `900` |"))
    #expect(guide.contains("| `roundingMode` | `up`, `nearest` or `none` | `up` |"))
  }

  @Test func eachExampleIsAValidFileThatMakesTheChange() throws {
    let site = ConfigProject(id: "website", name: "Website", archived: false)
    let folder = ConfigFolder(path: "/Users/example/work/client-a", projectID: nil)
    let expected = [
      document([
        client(
          "client-a", name: "Client A", projects: [site],
          folders: [folder, ConfigFolder(path: "/Users/example/work/client-a/site", projectID: "website")])
      ]),
      document([
        client(
          "client-a", name: "Client A", terms(amount(100), agentRate: amount(try #require(Decimal(string: "62.5")))))
      ]),
      ConfigDocument(
        settings: GlobalSettings(
          idleAfterSeconds: 240, attendedWaitLimitSeconds: 900, readingSecondsPer1000Tokens: 180,
          readingLimitSeconds: 600, agentRunLimitSeconds: 3600, roundingStepMinutes: 15, roundingMode: .up),
        clients: [client("client-a", name: "Client A", terms(attendedWaitLimitSeconds: 300))], ignoredFolders: [],
        sharedFolders: [], ignoredSites: [], ignoredApps: [], capture: .defaults),
      ConfigDocument(
        settings: GlobalSettings(
          idleAfterSeconds: 180, attendedWaitLimitSeconds: 900, readingSecondsPer1000Tokens: 180,
          readingLimitSeconds: 600, agentRunLimitSeconds: 7200, roundingStepMinutes: 6, roundingMode: .nearest),
        clients: [client("client-a", name: "Client A", terms(roundingMode: RoundingMode.none))], ignoredFolders: [],
        sharedFolders: [], ignoredSites: [], ignoredApps: [], capture: .defaults),
      document(
        [client("client-a", name: "Client A", archived: true)], ignoredFolders: ["/Users/example/play"],
        sharedFolders: ["/Users/example/work/shared"]),
    ]
    let examples = guide.components(separatedBy: "```yaml\n").dropFirst().map {
      $0.components(separatedBy: "\n```").first ?? ""
    }
    #expect(try examples.map { try readDocument(SampleYAML.tree($0)) } == expected)
  }

  private func guide(config: String) -> String {
    Config.guide(
      paths: ConfigPaths(config: config, schema: paths.schema, status: paths.status, guide: paths.guide),
      productName: "Sample")
  }

  private func keys(_ type: ConfigType) -> [ConfigKey] {
    guard case .map(let keys) = type else { return [] }
    return keys
  }
}
