import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct SharedFolderTests {
  private let clientA = Target.client(clientID: "client-a", projectID: nil)
  private let clientB = Target.client(clientID: "client-b", projectID: nil)

  private func rules(
    a: [String] = [], b: [String] = [], ignored: [String] = [], shared: [String] = []
  ) -> ConfigDocument {
    func folders(_ paths: [String]) -> [ConfigFolder] { paths.map { ConfigFolder(path: $0, projectID: nil) } }
    return document(
      [client("client-a", folders: folders(a)), client("client-b", folders: folders(b))], ignoredFolders: ignored,
      sharedFolders: shared)
  }

  private func rule(_ folder: String, in document: ConfigDocument) -> FolderRule? {
    ConfigHistory(versions: [version(1, document, from: "2026-01-01")]).rule(folder: folder, on: "2026-01-01")
  }

  private func sharedRule(_ path: String) -> FolderRule { FolderRule(path: path, target: .unassigned) }

  @Test func aFolderAtOrBelowASharedOneHasItsRule() {
    let rules = rules(shared: ["/work/shared"])
    for folder in ["/work/shared", "/work/shared/app", "/work/shared/app/deep"] {
      #expect(rule(folder, in: rules) == sharedRule("/work/shared"), "\(folder)")
    }
    #expect(rule("/work/shared-not", in: rules) == nil)
    #expect(rule("/work", in: rules) == nil)
  }

  @Test func aSharedFolderBelowAClientsTakesOnlyItsPart() {
    let rules = rules(a: ["/work", "/other"], shared: ["/work/shared"])
    #expect(rule("/work/shared/app", in: rules) == sharedRule("/work/shared"))
    #expect(rule("/work/app", in: rules) == FolderRule(path: "/work", target: clientA))
    #expect(rule("/other", in: rules) == FolderRule(path: "/other", target: clientA))
  }

  @Test func aLongerPathBelowASharedFolderDecides() {
    let rules = rules(b: ["/work/shared/b"], ignored: ["/work/shared/play"], shared: ["/work/shared"])
    #expect(rule("/work/shared/b/app", in: rules) == FolderRule(path: "/work/shared/b", target: clientB))
    #expect(rule("/work/shared/play/x", in: rules) == FolderRule(path: "/work/shared/play", target: .ignored))
    #expect(rule("/work/shared/c", in: rules) == sharedRule("/work/shared"))
  }

  @Test func letterCaseMakesNoDifference() {
    let rules = rules(a: ["/work"], shared: ["/Work/Shared"])
    #expect(rule("/work/SHARED/app", in: rules) == sharedRule("/Work/Shared"))
  }

  @Test func aFolderIsSharedFromTheDayOfItsVersion() {
    let history = ConfigHistory(versions: [
      version(1, rules(a: ["/work/shared"]), from: "2026-01-01"),
      version(2, rules(shared: ["/work/shared"]), from: "2026-01-10"),
    ])
    #expect(
      history.rule(folder: "/work/shared/app", on: "2026-01-09") == FolderRule(path: "/work/shared", target: clientA))
    #expect(history.rule(folder: "/work/shared/app", on: "2026-01-10") == sharedRule("/work/shared"))
  }

  @Test(arguments: 0..<300 as Range<UInt64>)
  func sharingOnePathChangesOnlyTheFoldersItDecides(seed: UInt64) throws {
    var random = RandomRules(generator: SeededGenerator(seed: seed))
    let paths = random.paths()
    let before = random.document(paths)
    let moved = try #require(paths.first)
    let after = sharing(moved, in: before)
    for folder in RandomRules<SeededGenerator>.everyFolder {
      let longest = paths.filter { covers($0, folder) }.max { $0.count < $1.count }
      let expected = longest == moved ? sharedRule(moved) : rule(folder, in: before)
      #expect(rule(folder, in: after) == expected, "\(folder) with \(moved) shared")
      #expect(rule(folder, in: after)?.path == longest)
    }
  }

  private func sharing(_ path: String, in document: ConfigDocument) -> ConfigDocument {
    document.replacing(
      clients: document.clients.map { client in client.replacing(folders: client.folders.filter { $0.path != path }) },
      ignoredFolders: document.ignoredFolders.filter { $0 != path },
      sharedFolders: document.sharedFolders.filter { $0.path != path } + [ConfigSharedFolder(path: path)])
  }

  private func covers(_ path: String, _ folder: String) -> Bool {
    folder == path || folder.hasPrefix(path + "/")
  }
}

private struct RandomRules<Generator: RandomNumberGenerator> {
  var generator: Generator

  static var everyFolder: [String] {
    let names = ["/a", "/b", "/ab"]
    let two = names.flatMap { first in names.map { first + $0 } }
    return names + two + two.flatMap { parent in names.map { parent + $0 } }
  }

  mutating func paths() -> [String] {
    Array(Self.everyFolder.shuffled(using: &generator).prefix(Int.random(in: 1...10, using: &generator)))
  }

  mutating func document(_ paths: [String]) -> ConfigDocument {
    let owners = paths.map { _ in Int.random(in: 0...3, using: &generator) }
    func owned(by owner: Int) -> [String] { zip(paths, owners).filter { $0.1 == owner }.map(\.0) }
    func folders(of owner: Int) -> [ConfigFolder] {
      owned(by: owner).map { ConfigFolder(path: $0, projectID: nil) }
    }
    return TrackerCoreTests.document(
      [client("client-a", folders: folders(of: 0)), client("client-b", folders: folders(of: 1))],
      ignoredFolders: owned(by: 2), sharedFolders: owned(by: 3))
  }
}
