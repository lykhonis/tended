import Testing
import TrackerCore
import TrackerStore

@testable import TrackerApp

@MainActor @Suite struct TodayPlacesTests {
  @Test func withoutAClientTheTimeOfTodayIsSplitByPlace() async throws {
    var day = InventedDay.ofWork()
    day.clients = []
    let today = try StoredToday(day)
    #expect(today.model.todayPlaces == nil && today.model.todayWithoutClient == nil)
    #expect(today.model.hasClients == nil && today.model.hasActiveClients == nil)
    await today.show()
    let result = try today.result()
    #expect(today.model.todayPlaces == result.places.first?.places)
    #expect(
      today.model.todayPlaces?.map(\.place) == [.folder("/work/a"), .folder("/play/tools"), .folder("/play/notes")])
    #expect(today.model.todayWithoutClient == result.unassigned.first?.time)
    #expect(today.model.todayWithoutClient == UnassignedTime(attentionSeconds: 4500, agentSeconds: 3600))
    #expect(today.model.hasClients == false && today.model.hasActiveClients == false)
    #expect(today.model.totals == [])
  }

  @Test func aClientIsThereFromTheLoadAfterItWasAddedAndStaysOnceArchived() async throws {
    var day = InventedDay.ofWork()
    day.clients = []
    let today = try StoredToday(day)
    await today.show()
    try InventedDay.store([InventedDay.clientA], in: today.database)
    await until { today.model.hasClients == true }
    #expect(today.model.hasClients == true && today.model.hasActiveClients == true)
    try InventedDay.store([InventedDay.clientA.replacing(archived: true)], in: today.database)
    await until { today.model.hasActiveClients == false }
    #expect(today.model.hasClients == true && today.model.hasActiveClients == false)
  }

  @Test func aFolderUnderTheRuleOfAClientIsInTheTotalsAndNoPlace() async throws {
    let today = try StoredToday(.ofWork())
    await today.show()
    #expect(today.model.totals?.map(\.clientID) == ["client-a"])
    #expect(today.model.todayPlaces?.map(\.place) == [.folder("/play/tools"), .folder("/play/notes")])
  }
}
