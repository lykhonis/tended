import Testing
import TrackerCore

@Suite struct ClientProposalTests {
  @Test func eachTopLevelFolderUnderTheCommonParentIsAClient() {
    let proposed = ClientProposal.propose(folders: [
      "/Users/example/work/client-b", "/Users/example/work/client-a/site", "/Users/example/work/client-a",
      "/Users/example/work/client-a/site/docs",
    ])
    #expect(
      proposed == [
        ProposedClient(name: "client-a", folder: "/Users/example/work/client-a", sessionCount: 3),
        ProposedClient(name: "client-b", folder: "/Users/example/work/client-b", sessionCount: 1),
      ])
  }

  @Test func theOneWithMostSessionsComesFirstThenByFolder() {
    let proposed = ClientProposal.propose(folders: ["/w/c", "/w/b", "/w/a/x", "/w/b", "/w/a"])
    #expect(proposed.map(\.folder) == ["/w/a", "/w/b", "/w/c"])
    #expect(ClientProposal.propose(folders: ["/w/a", "/w/z", "/w/z"]).map(\.folder) == ["/w/z", "/w/a"])
  }

  @Test func theOrderOfTheFoldersDoesNotMatter() {
    let folders = ["/w/c", "/w/b", "/w/a/x", "/w/b", "/w"]
    #expect(ClientProposal.propose(folders: folders) == ClientProposal.propose(folders: folders.reversed()))
  }

  @Test func namesThatBeginAlikeAreDifferentFolders() {
    #expect(ClientProposal.propose(folders: ["/w/a", "/w/ab"]).map(\.name) == ["a", "ab"])
  }

  @Test func foldersThatDifferOnlyInLetterCaseAreOneClient() {
    let folders = ["/Work/Acme", "/work/acme/site", "/work/other", "/work/ACME"]
    let expected = [
      ProposedClient(name: "ACME", folder: "/Work/ACME", sessionCount: 3),
      ProposedClient(name: "other", folder: "/Work/other", sessionCount: 1),
    ]
    #expect(ClientProposal.propose(folders: folders).map(\.sessionCount) == expected.map(\.sessionCount))
    #expect(ClientProposal.propose(folders: folders) == ClientProposal.propose(folders: folders.reversed()))
    #expect(ClientProposal.propose(folders: folders).map { $0.folder.lowercased() } == ["/work/acme", "/work/other"])
  }

  @Test func aFolderIsNamedAsItsSessionsNameIt() {
    let proposed = ClientProposal.propose(folders: ["/Work/a", "/work/b", "/work/b/c"])
    #expect(proposed.map(\.folder) == ["/work/b", "/Work/a"])
  }

  @Test func aFolderWithALongRunOfMarksIsLeftOutAndTakesNoTime() {
    for marks in [Marks.alternating(120_000), Marks.blocks(120_000)] {
      let time = ContinuousClock().measure {
        #expect(ClientProposal.propose(folders: ["/" + marks, "/w/" + marks, "/w/a"]).map(\.name) == ["a"])
      }
      #expect(time < .seconds(2))
    }
  }

  /// Folders as long as a path may be, each of many sessions.
  @Test func foldersOfManySessionsAreComparedOnce() {
    let folders = (0..<20).map { "/w/\($0)" + Marks.blocks(1000) }
    let sessions = (0..<200).flatMap { _ in folders }
    var proposed: [ProposedClient] = []
    let time = ContinuousClock().measure { proposed = ClientProposal.propose(folders: sessions) }
    #expect(proposed.map(\.sessionCount) == Array(repeating: 200, count: 20))
    #expect(time < .seconds(5))
  }

  /// A folder can have a longer name than a client. A woman at a computer is one character of three scalars.
  @Test func aNameIsNoLongerThanThatOfAClientAndEndsWithAWholeCharacter() {
    func name(_ folder: String) -> [String] {
      ClientProposal.propose(folders: ["/w/\(folder)", "/w/z"]).map(\.name).filter { $0 != "z" }
    }
    let exact = String(repeating: "a", count: 100)
    #expect(name(exact) == [exact])
    #expect(name(exact + "b") == [exact])
    let women = String(repeating: "👩‍💻", count: 33)
    #expect(name(women + "a") == [women + "a"])
    #expect(name(women + "👩‍💻") == [women])
    #expect(name(String(repeating: "a", count: 99) + "e\u{301}b") == [String(repeating: "a", count: 99)])
    #expect(name("e" + String(repeating: "\u{301}", count: 100)) == [""])
  }

  /// The name proposed for each folder in `/w`, which are given with the last one first and most sessions in it.
  private func names(_ folders: [String]) -> [String?] {
    let sessions = folders.enumerated().reversed().flatMap { Array(repeating: "/w/\($1)", count: $0 + 1) }
    let proposed = ClientProposal.propose(folders: sessions)
    #expect(proposed == ClientProposal.propose(folders: sessions.reversed()))
    return folders.map { folder in proposed.first { $0.folder == "/w/\(folder)" }?.name }
  }

  /// The first by folder has none, whatever the number of sessions.
  @Test func namesThatACutMakesEqualGetANumber() {
    let cut = String(repeating: "a", count: 100)
    let shorter = String(repeating: "a", count: 98)
    #expect(names([cut + "1", cut + "2"]) == [cut, shorter + " 2"])
    let many = names((10..<22).map { "\(cut)\($0)" })
    #expect(many == [cut] + (2..<10).map { "\(shorter) \($0)" } + (10..<13).map { "\(shorter.dropLast()) \($0)" })
  }

  @Test func theNumberIsAddedAfterAWholeCharacter() {
    let women = String(repeating: "👩‍💻", count: 32)
    #expect(names([women + "aaaa1", women + "aaaa2"]) == [women + "aaaa", women + "aa 2"])
    let last = String(repeating: "👩‍💻", count: 33)
    #expect(names([last + "a1", last + "a2"]) == [last + "a", women + " 2"])
  }

  @Test func aNameThatIsNotCutIsKeptAndNotGivenToAnother() {
    let cut = String(repeating: "a", count: 100)
    let second = String(repeating: "a", count: 98) + " 2"
    let third = String(repeating: "a", count: 98) + " 3"
    #expect(names([second, cut + "1", cut + "2"]) == [second, cut, third])
    #expect(names([cut, cut + "1", cut + "2"]) == [cut, second, third])
    #expect(names([second, cut, cut + "1"]) == [second, cut, third])
  }

  /// No number fits after a character that is as long as a name may be.
  @Test func aNameWithoutAWholeCharacterStaysEmpty() {
    let long = "e" + String(repeating: "\u{301}", count: 100)
    #expect(names([long + "1", long + "2", "z"]) == ["", "", "z"])
    let whole = "e" + String(repeating: "\u{301}", count: 99)
    #expect(names([whole + "1", whole + "2"]) == [whole, ""])
  }

  @Test func theFolderOfAShortenedNameIsWhole() {
    let folder = "/w/" + String(repeating: "a", count: 300)
    let proposed = ClientProposal.propose(folders: [folder])
    #expect(proposed.map(\.folder) == [folder])
    let clients = proposed.map {
      client("client-a", name: $0.name, folders: [ConfigFolder(path: $0.folder, projectID: nil)])
    }
    #expect(Config.validate(document(clients), current: Config.empty) == [])
  }

  @Test func aSingleFolderIsOneClient() {
    let expected = [ProposedClient(name: "a", folder: "/w/a", sessionCount: 2)]
    #expect(ClientProposal.propose(folders: ["/w/a", "/w/a"]) == expected)
    #expect(ClientProposal.propose(folders: ["/w/a", "/w/a/site"]) == expected)
  }

  @Test func aSessionInTheCommonParentItselfIsLeftOut() {
    #expect(ClientProposal.propose(folders: ["/w", "/w/a", "/w/b/site"]).map(\.folder) == ["/w/a", "/w/b"])
  }

  @Test func foldersUnderTheRootHaveItAsTheirParent() {
    #expect(ClientProposal.propose(folders: ["/a/x", "/b"]).map(\.folder) == ["/a", "/b"])
  }

  @Test func whatTheConfigurationWouldRefuseIsLeftOut() {
    #expect(ClientProposal.propose(folders: []) == [])
    #expect(ClientProposal.propose(folders: ["", "/", "work", "/w/../a", "/w/a\nb"]) == [])
    #expect(ClientProposal.propose(folders: ["/", "/w/a", "/w/b"]).map(\.folder) == ["/w/a", "/w/b"])
  }

  @Test func theProposalIsAValidConfiguration() {
    let proposed = ClientProposal.propose(
      folders: ["/w/Client A", "/w/日本", "/w/client-a", "/w/B/x"]
        + (1...3).map { "/w/" + String(repeating: "a", count: 100) + "\($0)" })
    let clients = proposed.reduce(into: [ConfigClient]()) { clients, item in
      clients.append(
        client(
          Config.makeID(name: item.name, taken: Set(clients.map(\.id))), name: item.name,
          folders: [ConfigFolder(path: item.folder, projectID: nil)]))
    }
    #expect(clients.count == 7)
    #expect(Config.validate(document(clients), current: Config.empty) == [])
  }
}
