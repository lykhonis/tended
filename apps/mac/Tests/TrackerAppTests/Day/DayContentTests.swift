import Testing
import TrackerCore

@testable import TrackerApp

@Suite struct DayContentTests {
  private func content(_ input: CalculationInput) -> (content: DayContent, result: CalculationResult) {
    let result = Calculation.run(input)
    return (
      DayContent(day: InventedDay.day, range: input.range, result: result, document: input.config.current), result
    )
  }

  private func content(_ day: InventedDay) -> (content: DayContent, result: CalculationResult) { content(day.input()) }

  @Test func theLanesOfAClientHoldTheSegmentsOfTheCalculationUnchanged() throws {
    let (content, result) = content(.ofWork())
    let lanes = try #require(content.clients.first)
    let isOfClient = { (target: Target) in target == .client(clientID: "client-a", projectID: nil) }
    #expect(lanes.owner == .client("client-a") && lanes.own.united() == [InventedDay.wholeMorning])
    #expect(lanes.own == result.attention.filter { isOfClient($0.target) }.map(\.range))
    #expect(lanes.agents == result.agentRuns.filter { isOfClient($0.target) }.map(\.range))
    #expect(lanes.agents == [TimeRange(start: InventedDay.at("10:30"), end: InventedDay.at("11:30"))])
  }

  @Test func everyClientOfWhomWorkCanBeHasLanesInTheOrderOfTheConfiguration() {
    let (content, _) = content(.ofWork())
    #expect(content.clients.map(\.owner) == [.client("client-a"), .client("client-b")])
    #expect(content.clients.last?.own == [] && content.clients.last?.agents == [])
    #expect(content.targets.map(\.clientID) == ["client-a", "client-b"])
  }

  @Test func theLanesAndSessionsOfThePlacesAreThoseOfTheCalculationInItsOrder() throws {
    let (content, result) = content(.ofWork())
    let places = try #require(result.places.first?.places)
    #expect(places.map(\.place) == [.folder("/play/tools"), .folder("/play/notes")])
    #expect(content.places.map(\.owner) == places.map { .place($0.place) })
    #expect(content.places.map(\.own) == places.map(\.attention))
    #expect(content.places.map(\.agents) == places.map(\.agent))
    #expect(content.places.map(\.time) == places.map(\.time))
    #expect(content.places.map { $0.sessions.map(\.id) } == places.map { $0.sessions.map(\.sessionID) })
    #expect(content.places.map { $0.sessions.map(\.time) } == places.map { $0.sessions.map(\.time) })
    #expect(content.places.map(\.name) == ["tools", "notes"])
  }

  @Test func aSessionWithoutATitleAndOneThatWasNeverSeenAreUntitled() throws {
    var day = InventedDay.ofWork()
    day.add(
      .sessionSeen(SessionFacts(directory: "/play/below", parentID: "ses-unseen", title: "Look up")),
      session: "ses-below", at: "08:30")
    day.agent("ses-below", from: "10:00", until: "10:02")
    let (content, result) = content(day)
    #expect(!result.sessions.contains { $0.id == "ses-unseen" })
    #expect(content.places.map { $0.sessions.map(\.id) } == [["ses-tools"], ["ses-notes"], ["ses-unseen"]])
    #expect(
      content.places.map { $0.sessions.map(\.title) } == [["Tidy up"], ["Untitled session"], ["Untitled session"]])
    #expect(content.places.last?.sessions.first?.agents.count == 1 && content.places.last?.name == "No folder")
  }

  @Test func aSessionHasALaneOfItsOwnTimeAndItsRunsAlsoUnderAClient() throws {
    var day = InventedDay.ofWork()
    day.agent("ses-tools", from: "11:40", until: "11:44")
    let (content, _) = content(day)
    let tools = try #require(content.places.first?.sessions.first)
    #expect(tools.own.united() == [TimeRange(start: InventedDay.at("11:35"), end: InventedDay.at("11:45"))])
    #expect(tools.agents == [TimeRange(start: InventedDay.at("11:40"), end: InventedDay.at("11:44"))])
    let ofClient = try #require(content.clients.first?.sessions)
    #expect(ofClient.map(\.id) == ["ses-copy", "ses-agent"] && ofClient.map(\.title) == ["Site copy", "Site layout"])
    #expect(
      ofClient.map { $0.own.united() } == [[InventedDay.wholeMorning], []] && ofClient.map(\.time) == [nil, nil])
  }

  @Test func theWorkOfASubagentIsInTheLaneOfItsTopLevelSession() throws {
    var day = InventedDay.ofWork()
    day.add(
      .sessionSeen(SessionFacts(directory: "/play/tools", parentID: "ses-tools", title: "Look up")),
      session: "ses-below", at: "11:36")
    day.agent("ses-below", from: "11:37", until: "11:42")
    let sessions = try #require(content(day).content.places.first?.sessions)
    #expect(sessions.map(\.id) == ["ses-tools"])
    #expect(sessions.first?.agents == [TimeRange(start: InventedDay.at("11:37"), end: InventedDay.at("11:42"))])
  }

  @Test func withoutAClientThereAreLanesOfPlacesOnlyAndNobodyToAssignTo() {
    var day = InventedDay.ofWork()
    day.clients = []
    let (content, _) = content(day)
    #expect(content.clients.isEmpty && content.places.count == 3)
    #expect(content.targets.isEmpty && !content.hasClients)
  }

  @Test func withArchivedClientsOnlyTheirTimeStaysAndNobodyIsThereToAssignTo() {
    var day = InventedDay.ofWork()
    day.clients = [InventedDay.clientA, InventedDay.clientB].map { $0.replacing(archived: true) }
    let (content, _) = content(day)
    #expect(content.clients.map(\.owner) == [.client("client-a")] && content.hasClients)
    #expect(content.clients.first?.own.united() == [InventedDay.wholeMorning] && content.clients.first?.target == nil)
    #expect(content.targets.isEmpty)
  }

  @Test func activeProjectsCanBeAssignedToAndArchivedOnesNot() {
    var day = InventedDay.ofWork()
    let projects = [("website", false), ("retired", true)].map {
      ConfigProject(id: $0, name: $0.capitalized, archived: $1)
    }
    day.clients = [InventedDay.clientA.replacing(name: "Client A", projects: projects)]
    let (content, _) = content(day)
    #expect(content.targets.map(\.name) == ["Client A", "Client A, Website"])
    #expect(content.clients.first?.projects.map(\.projectID) == ["website"])
  }

  @Test func aSharedPlaceIsMarkedAndStandsFirst() {
    let (day, config) = InventedDay.ofASharedFolder()
    let (content, _) = content(day.input(under: config))
    #expect(content.places.map(\.name) == ["tools", "notes"] && content.places.map(\.isShared) == [true, false])
    #expect(content.clients.allSatisfy { !$0.isShared })
  }

  @Test func otherAppsHaveOneLaneAndNoSessions() throws {
    var day = InventedDay()
    day.input(from: "09:00", until: "09:30")
    let place = try #require(content(day).content.places.first)
    #expect(place.owner == .place(.otherApps) && place.name == "Other apps")
    #expect(place.agents == nil && !place.own.isEmpty && place.sessions.isEmpty)
  }

  @Test func aDayInManyFoldersHasAPairOfLanesForEachInTheOrderOfTheCalculation() {
    let (content, result) = content(.ofManyFolders(54))
    #expect(content.places.count == 54 && content.places.allSatisfy { $0.agents?.isEmpty == false })
    #expect(content.places.map(\.owner) == result.places.first?.places.map { .place($0.place) })
  }

  @Test func rowsAreTheLanesAndTheSessionsFromTopToBottom() {
    let rows = content(.ofWork()).content.rows
    let (a, b) = (LaneGroup.Owner.client("client-a"), LaneGroup.Owner.client("client-b"))
    let (tools, notes) = (LaneGroup.Owner.place(.folder("/play/tools")), LaneGroup.Owner.place(.folder("/play/notes")))
    #expect(
      rows == [
        DayRow(owner: a), DayRow(owner: a, sessionID: "ses-copy"), DayRow(owner: a, sessionID: "ses-agent"),
        DayRow(owner: b), DayRow(owner: tools), DayRow(owner: tools, sessionID: "ses-tools"), DayRow(owner: notes),
        DayRow(owner: notes, sessionID: "ses-notes"),
      ])
  }

  private func drawn(_ day: InventedDay, _ folder: String, _ session: String) throws -> (drawn: Int64, written: Int?) {
    let input = day.input()
    let content = DayContent(
      day: InventedDay.day, range: input.range, result: Calculation.run(input), document: input.config.current)
    let place = try #require(content.places.first { $0.owner == .place(.folder(folder)) })
    let lane = try #require(place.sessions.first { $0.id == session })
    return (lane.agents.united().reduce(0) { $0 + $1.end - $1.start } / 1000, lane.time?.agentSeconds)
  }

  @Test func aSessionOfTwoFoldersIsDrawnInEachOnlyWithTheTimeThere() throws {
    var day = InventedDay()
    day.seen("ses-1", in: "/play/a")
    day.seen("ses-2", in: "/play/b")
    day.add(.promptSent(messageID: "m1", automation: false), session: "ses-1", at: "09:00")
    day.agent("ses-1", from: "09:00", until: "09:30")
    day.agent("ses-2", from: "09:00", until: "09:30")
    day.add(.sessionSeen(SessionFacts(directory: "/play/b")), session: "ses-1", at: "09:35")
    day.add(.promptSent(messageID: "m2", automation: false), session: "ses-1", at: "09:40")
    day.agent("ses-1", from: "09:40", until: "09:50")
    let inB = try drawn(day, "/play/b", "ses-1")
    #expect(inB.drawn == 600 && inB.written == 600, "\(inB)")
  }

  @Test func theRunOfAnAutomationIsNotDrawn() throws {
    var day = InventedDay()
    for id in ["ses-1", "ses-2"] { day.seen(id, in: "/play/a") }
    day.add(.promptSent(messageID: "m1", automation: true), session: "ses-1", at: "09:00")
    day.agent("ses-1", from: "09:00", until: "09:30")
    day.agent("ses-2", from: "09:00", until: "09:30")
    day.add(.promptSent(messageID: "m2", automation: false), session: "ses-1", at: "09:40")
    day.agent("ses-1", from: "09:40", until: "09:50")
    let lane = try drawn(day, "/play/a", "ses-1")
    #expect(lane.drawn == 600 && lane.written == 600, "\(lane)")
  }
}
