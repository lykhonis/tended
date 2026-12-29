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
    let proposed = ClientProposal.propose(folders: ["/w/Client A", "/w/日本", "/w/client-a", "/w/B/x"])
    let clients = proposed.reduce(into: [ConfigClient]()) { clients, item in
      clients.append(
        client(
          Config.makeID(name: item.name, taken: Set(clients.map(\.id))), name: item.name,
          folders: [ConfigFolder(path: item.folder, projectID: nil)]))
    }
    #expect(clients.count == 4)
    #expect(Config.validate(document(clients), current: Config.empty) == [])
  }
}
