import Testing
import TrackerCore

@Suite struct FolderTargetTests {
  private let website = Target.client(clientID: "client-a", projectID: "website")
  private let clientA = Target.client(clientID: "client-a", projectID: nil)
  private let clientB = Target.client(clientID: "client-b", projectID: nil)

  private func clientADocument(_ folders: [ConfigFolder], ignoredFolders: [String] = []) -> ConfigDocument {
    document(
      [
        client(
          "client-a", projects: [ConfigProject(id: "website", name: "Website", archived: false)], folders: folders)
      ], ignoredFolders: ignoredFolders)
  }

  @Test func theLongestPathDecides() {
    let rules = clientADocument(
      [ConfigFolder(path: "/work/a", projectID: nil), ConfigFolder(path: "/work/a/site", projectID: "website")],
      ignoredFolders: ["/work/a/site/play", "/work"])
    let history = ConfigHistory(versions: [version(1, rules, from: "2026-01-01")])
    func target(_ folder: String) -> Target { history.target(folder: folder, on: "2026-01-01") }
    #expect(target("/work/a") == clientA)
    #expect(target("/work/a/other") == clientA)
    #expect(target("/work/a/site") == website)
    #expect(target("/work/a/site/src/deep") == website)
    #expect(target("/work/a/site/play/x") == .ignored)
    #expect(target("/work/b") == .ignored)
    #expect(target("/elsewhere") == .unassigned)
    #expect(target("/") == .unassigned)
  }

  @Test func aPathCoversOnlyWholeFolderNames() {
    let history = ConfigHistory(versions: [
      version(1, clientADocument([ConfigFolder(path: "/work/a", projectID: nil)]), from: "2026-01-01")
    ])
    #expect(history.target(folder: "/work/ab", on: "2026-01-01") == .unassigned)
    #expect(history.target(folder: "/work", on: "2026-01-01") == .unassigned)
  }

  @Test func aSlashSeparatesWhateverFollowsIt() {
    let history = ConfigHistory(versions: [
      version(1, clientADocument([ConfigFolder(path: "/work/a", projectID: nil)]), from: "2026-01-01")
    ])
    #expect(history.target(folder: "/work/a/\u{301}x", on: "2026-01-01") == clientA)
    #expect(history.target(folder: "/work/a\u{301}/x", on: "2026-01-01") == .unassigned)
  }

  @Test(arguments: [("/work/\u{e9}", "/work/e\u{301}/x"), ("/work/e\u{301}", "/work/\u{e9}/x")])
  func bothFormsOfAnAccentedLetterAreOneName(path: String, folder: String) {
    let history = ConfigHistory(versions: [
      version(1, clientADocument([ConfigFolder(path: path, projectID: nil)]), from: "2026-01-01")
    ])
    #expect(history.target(folder: folder, on: "2026-01-01") == clientA)
  }

  @Test func aRuleAppliesFromItsDay() {
    let folder = "/work/a"
    let history = ConfigHistory(versions: [
      version(1, clientADocument([ConfigFolder(path: folder, projectID: nil)]), from: "2026-01-05"),
      version(2, clientADocument([ConfigFolder(path: folder, projectID: "website")]), from: "2026-01-10"),
      version(3, clientADocument([], ignoredFolders: [folder]), from: "2026-01-15"),
      version(4, clientADocument([]), from: "2026-01-20"),
    ])
    #expect(history.target(folder: folder, on: "2026-01-04") == .unassigned)
    #expect(history.target(folder: folder, on: "2026-01-05") == clientA)
    #expect(history.target(folder: folder, on: "2026-01-10") == website)
    #expect(history.target(folder: folder, on: "2026-01-15") == .ignored)
    #expect(history.target(folder: folder, on: "2026-01-20") == .unassigned)
  }

  @Test func aRemovedPathLeavesTheDecisionToTheNextLongest() {
    let wide = ConfigFolder(path: "/work", projectID: nil)
    let both = document([
      client("client-a", folders: [wide]),
      client("client-b", folders: [ConfigFolder(path: "/work/b", projectID: nil)]),
    ])
    let one = document([client("client-a", folders: [wide]), client("client-b")])
    let history = ConfigHistory(versions: [
      version(1, both, from: "2026-01-01"), version(2, one, from: "2026-01-10"),
    ])
    #expect(history.target(folder: "/work/b/x", on: "2026-01-09") == clientB)
    #expect(history.target(folder: "/work/b/x", on: "2026-01-10") == clientA)
  }
}
