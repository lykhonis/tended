import Testing
import TrackerCore

@Suite struct ClientPresenceTests {
  @Test func withNoClientBothAreFalse() {
    let none = document()
    #expect(!none.hasClients)
    #expect(!none.hasActiveClients)
  }

  @Test func withArchivedClientsOnlyTheDocumentHasClientsAndNoActiveOne() {
    let archived = document([client("client-a", archived: true), client("client-b", archived: true)])
    #expect(archived.hasClients)
    #expect(!archived.hasActiveClients)
  }

  @Test func oneClientThatIsNotArchivedMakesBothTrue() {
    let mixed = document([client("client-a", archived: true), client("client-b")])
    #expect(mixed.hasClients)
    #expect(mixed.hasActiveClients)
  }
}
