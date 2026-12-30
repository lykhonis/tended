import Testing
import TrackerCore
import TrackerTestSupport

/// A rule covers a folder whatever the letter case of either, as the reader compares two paths.
@Suite struct FolderCaseTests {
  private let clientA = Target.client(clientID: "client-a", projectID: nil)
  private let clientB = Target.client(clientID: "client-b", projectID: nil)

  private func rules(a: [String] = [], b: [String] = [], ignored: [String] = []) -> ConfigDocument {
    func folders(_ paths: [String]) -> [ConfigFolder] { paths.map { ConfigFolder(path: $0, projectID: nil) } }
    return document(
      [client("client-a", folders: folders(a)), client("client-b", folders: folders(b))], ignoredFolders: ignored)
  }

  private func rule(_ folder: String, in document: ConfigDocument) -> FolderRule? {
    ConfigHistory(versions: [version(1, document, from: "2026-01-01")]).rule(folder: folder, on: "2026-01-01")
  }

  /// Whether the reader refuses the second path as the folder of the first.
  private func isDuplicate(_ first: String, _ second: String) -> Bool {
    let issues = Config.validate(document(ignoredFolders: [first, second]), current: Config.empty)
    #expect(issues.allSatisfy { $0.code == .duplicatePath })
    return !issues.isEmpty
  }

  @Test func letterCaseMakesNoDifferenceAndTheRuleKeepsItsPath() {
    let rules = rules(a: ["/Users/me/Work"])
    let expected = FolderRule(path: "/Users/me/Work", target: clientA)
    for folder in ["/users/me/work/site", "/USERS/ME/WORK", "/Users/me/Work/Site"] {
      #expect(rule(folder, in: rules) == expected, "\(folder)")
    }
  }

  @Test func theLongestRuleWinsInAnyLetterCase() {
    let rules = rules(a: ["/Work", "/WORK/a/Site"], b: ["/work/A"])
    #expect(rule("/work/a/site/src", in: rules) == FolderRule(path: "/WORK/a/Site", target: clientA))
    #expect(rule("/WORK/a/other", in: rules) == FolderRule(path: "/work/A", target: clientB))
    #expect(rule("/work/b", in: rules) == FolderRule(path: "/Work", target: clientA))
  }

  @Test func aNameThatOnlyBeginsAlikeIsAnotherFolder() {
    #expect(rule("/workshop", in: rules(a: ["/work"])) == nil)
    #expect(rule("/WORKSHOP/a", in: rules(a: ["/work"])) == nil)
  }

  @Test func anIgnoredFolderInAnotherLetterCaseIsIgnored() {
    let rules = rules(a: ["/work"], ignored: ["/Work/Play"])
    #expect(rule("/work/play/x", in: rules) == FolderRule(path: "/Work/Play", target: .ignored))
  }

  @Test func aNewSpellingAppliesFromItsDay() {
    let history = ConfigHistory(versions: [
      version(1, rules(a: ["/Work/Site"]), from: "2026-01-05"),
      version(2, rules(a: ["/work/site"]), from: "2026-01-10"),
      version(3, rules(b: ["/WORK/site"]), from: "2026-01-15"),
      version(4, rules(), from: "2026-01-20"),
    ])
    for folder in ["/Work/Site", "/work/site/x"] {
      func rule(_ day: LocalDay) -> FolderRule? { history.rule(folder: folder, on: day) }
      #expect(rule("2026-01-04") == nil)
      #expect(rule("2026-01-09") == FolderRule(path: "/Work/Site", target: clientA))
      #expect(rule("2026-01-10") == FolderRule(path: "/work/site", target: clientA))
      #expect(rule("2026-01-15") == FolderRule(path: "/WORK/site", target: clientB))
      #expect(rule("2026-01-20") == nil)
    }
  }

  /// The spellings are one rule, of which the highest version that has started decides.
  @Test func aLaterVersionFromAnEarlierDayReplacesEverySpelling() {
    func rule(_ last: ConfigDocument) -> FolderRule? {
      ConfigHistory(versions: [
        version(1, rules(a: ["/Work"]), from: "2026-01-01"), version(2, rules(b: ["/work"]), from: "2026-01-20"),
        version(3, last, from: "2026-01-10"),
      ]).rule(folder: "/work/x", on: "2026-01-15")
    }
    #expect(rule(rules()) == nil)
    #expect(rule(rules(ignored: ["/work"])) == FolderRule(path: "/work", target: .ignored))
    #expect(rule(rules(b: ["/WORK"])) == FolderRule(path: "/WORK", target: clientB))
  }

  /// The reader refuses such a version. Several folders, because an order left to chance could be right for one.
  @Test func ofTwoSpellingsInOneVersionTheFirstInOrderDecides() {
    let names = ["a", "b", "c", "d", "e", "f", "g", "h"]
    let rules = rules(a: names.map { "/Work/\($0)" }, ignored: names.map { "/work/\($0)" })
    for name in names {
      #expect(rule("/work/\(name)/x", in: rules) == FolderRule(path: "/Work/\(name)", target: clientA))
    }
  }

  @Test func ofTwoVersionsFromOneDayTheLaterOneCounts() {
    func rule(_ last: ConfigDocument) -> FolderRule? {
      ConfigHistory(versions: [
        version(1, rules(a: ["/Work"]), from: "2026-01-05"), version(2, last, from: "2026-01-05"),
      ]).rule(folder: "/WORK/x", on: "2026-01-05")
    }
    #expect(rule(rules(b: ["/work"])) == FolderRule(path: "/work", target: clientB))
    #expect(rule(rules(a: ["/work"])) == FolderRule(path: "/work", target: clientA))
    #expect(rule(rules()) == nil)
  }

  /// An empty name is a name like any other: `/` has two, and an empty path has one, with which every absolute path
  /// begins.
  @Test(arguments: [
    ("/", ["/", "//x"], ["", "/x", "x"]), ("//x", ["//x", "//X/y"], ["", "/", "/x", "//", "//xy"]),
    ("", ["", "/", "//x", "/x"], ["x", "x/y"]), ("/x", ["/x", "/X/", "/x//y"], ["", "/", "//x"]),
  ])
  func anEmptyNameIsComparedLikeAnyOther(path: String, covered: [String], others: [String]) {
    let rules = rules(a: [path])
    for folder in covered {
      #expect(rule(folder, in: rules) == FolderRule(path: path, target: clientA), "\(folder)")
    }
    for folder in others {
      #expect(rule(folder, in: rules) == nil, "\(folder)")
    }
  }

  @Test func aFolderLongerThanAPathMayBeHasNoRule() {
    let longest = "/work/" + String(repeating: "a", count: 1018)
    #expect(longest.unicodeScalars.count == 1024)
    for rules in [rules(a: ["/work"]), rules(a: [longest])] {
      #expect(rule(longest, in: rules)?.target == clientA)
      #expect(rule(longest + "a", in: rules) == nil)
      #expect(rule(longest + "/", in: rules) == nil)
    }
  }

  @Test func aFolderWithALongRunOfMarksTakesNoTime() {
    let rules = rules(a: ["/work", "/work/a"])
    for marks in [Marks.alternating(120_000), Marks.blocks(120_000)] {
      let time = ContinuousClock().measure { #expect(rule("/work/" + marks, in: rules) == nil) }
      #expect(time < .seconds(2))
    }
  }

  @Test(arguments: [
    ("/\u{130}", "/i\u{307}", true), ("/\u{130}", "/I\u{307}", true), ("/\u{130}", "/i", false),
    ("/\u{130}", "/\u{131}", false), ("/stra\u{df}e", "/STRASSE", true), ("/stra\u{df}e", "/strase", false),
    ("/\u{c9}", "/e\u{301}", true), ("/\u{c9}", "/e", false), ("/a/\u{301}X", "/A/\u{301}x", true),
    ("/a/\u{301}x", "/a\u{301}/x", false), ("/a/\u{301}x", "/a/x", false),
  ])
  func aNameIsComparedAsTheReaderComparesIt(first: String, second: String, isOneFolder: Bool) {
    #expect(isDuplicate(first, second) == isOneFolder)
    #expect((rule(second + "/x", in: rules(a: [first])) != nil) == isOneFolder)
    #expect((rule(first + "/x", in: rules(a: [second])) != nil) == isOneFolder)
  }

  @Test func pathsThatTheReaderCallsOneFolderHaveOneRule() {
    let spellings = [
      ["a", "A"], ["e\u{301}", "\u{c9}"], ["ss", "\u{df}", "S\u{17f}"], ["\u{130}", "i\u{307}"], ["\u{131}"],
      ["i", "I"], ["\u{301}\u{316}", "\u{316}\u{301}"], ["\u{3c3}", "\u{3a3}", "\u{3c2}"],
    ]
    var generator = SeededGenerator(seed: 41)
    func path(_ letters: [[Int]]) -> String {
      letters.map { name in
        "/" + name.map { spellings[$0].randomElement(using: &generator) ?? "" }.joined()
      }.joined()
    }
    func letters() -> [[Int]] {
      (0..<Int.random(in: 1...3, using: &generator)).map { _ in
        (0..<Int.random(in: 1...2, using: &generator)).map { _ in
          Int.random(in: spellings.indices, using: &generator)
        }
      }
    }
    var duplicates = 0
    for _ in 0..<1000 {
      let first = letters()
      let second = Bool.random(using: &generator) ? first : letters()
      let (left, right) = (path(first), path(second))
      let isOneFolder = isDuplicate(left, right)
      duplicates += isOneFolder ? 1 : 0
      if first.count == second.count {
        #expect((rule(right, in: rules(a: [left])) != nil) == isOneFolder, "\(left) and \(right)")
      }
      guard isOneFolder else { continue }
      let parent = path([first[0]])
      let others = rules(a: [parent], ignored: isDuplicate(parent, left) ? [] : [path(first)])
      #expect(rule(left, in: others) != nil)
      #expect(rule(left, in: others) == rule(right, in: others), "\(left) and \(right)")
    }
    #expect(duplicates > 400)
  }
}
