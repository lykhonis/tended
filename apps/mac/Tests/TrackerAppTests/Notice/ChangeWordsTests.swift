import Testing
import TrackerCore

@testable import TrackerApp

@Suite struct ChangeWordsTests {
  @Test(arguments: [
    (ConfigChange.rate, "client-a, rate: 100 → 110"),
    (ConfigChange(path: "/clients/client-a/rate", before: nil, after: "110"), "client-a, rate: none → 110"),
    (ConfigChange(path: "/clients/client-a/rate", before: "100", after: nil), "client-a, rate: 100 → none"),
    (
      ConfigChange(path: "/settings/idleAfterSeconds", before: "180", after: "300"),
      "settings, idleAfterSeconds: 180 → 300"
    ),
    (
      ConfigChange(path: "/clients/client-b/folders/~1work~1b/path", before: nil, after: "/work/b"),
      "client-b, folders, /work/b, path: none → /work/b"
    ),
    (
      ConfigChange(path: "/ignoredFolders/~1work~1clients", before: nil, after: "/work/clients"),
      "ignoredFolders, /work/clients: none → /work/clients"
    ),
    (
      ConfigChange(path: "/clients/clients/name", before: "Client A", after: "Client B"),
      "clients, name: Client A → Client B"
    ),
  ])
  func aChangeIsNamedByItsPlaceWithTheValueBeforeAndAfter(change: ConfigChange, words: String) {
    #expect(ChangeWords(change).sentence == words)
  }
}
