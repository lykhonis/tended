import Testing

@testable import TrackerCore

@Suite struct PlacesTests {
  private static let firstDay: LocalDay = "2026-01-05"

  private func time(_ attention: Int, _ agent: Int) -> UnassignedTime {
    UnassignedTime(attentionSeconds: attention, agentSeconds: agent)
  }

  private func range(_ start: Moment, _ end: Moment) -> TimeRange {
    TimeRange(start: start.milliseconds, end: end.milliseconds)
  }

  private func places(_ result: CalculationResult, on day: LocalDay = firstDay) -> [UnassignedPlace] {
    result.places.first { $0.day == day }?.places ?? []
  }

  private func figures(_ result: CalculationResult, on day: LocalDay = firstDay) -> [WorkPlace: UnassignedTime] {
    Dictionary(uniqueKeysWithValues: places(result, on: day).map { ($0.place, $0.time) })
  }

  private func attention(_ places: [UnassignedPlace]) -> [[TimeRange]] {
    places.map { $0.attention.united() }
  }

  private func presenceExample(folder: String) -> DayBuilder {
    var day = DayBuilder()
    day.seen("ses-a", folder: folder, at: "08:00")
    day.inFront("ses-a", from: "10:00", until: "10:15")
    day.input("10:00", "10:02:30", "10:09", "10:10")
    day.prompt("ses-a", at: "10:02:30")
    day.agentRun("ses-a", from: "10:02:30", until: "10:07:30")
    day.response("ses-a", tokens: 2000, at: "10:07:30")
    return day
  }

  @Test func theExampleOfPresenceGivesTheFolderBothFiguresInFull() {
    let result = presenceExample(folder: "/work/notes").result()
    #expect(figures(result) == [.folder("/work/notes"): time(570, 300)])
    #expect(result.unassigned == [UnassignedDay(day: Self.firstDay, time: time(570, 300))])
  }

  @Test func sevenFoldersWithOneAgentMinuteAtOnceAreSevenPlacesAndOneMinuteOfTheDay() {
    var day = DayBuilder()
    for number in 1...7 {
      day.seen("ses-\(number)", folder: "/work/p\(number)", at: "08:00")
      day.agentRun("ses-\(number)", from: "10:00", until: "10:01")
    }
    let result = day.result()
    #expect(places(result).map(\.place) == (1...7).map { .folder("/work/p\($0)") })
    #expect(places(result).map(\.time) == Array(repeating: time(0, 60), count: 7))
    #expect(result.unassigned == [UnassignedDay(day: Self.firstDay, time: time(0, 60))])
  }

  private func threeFolders(ownInsideAgent: Bool) -> DayBuilder {
    var day = DayBuilder()
    for (session, folder) in [("ses-notes", "notes"), ("ses-app", "app"), ("ses-site", "website")] {
      day.seen(session, folder: "/work/\(folder)", at: "08:00")
    }
    day.inFront("ses-notes", from: "12:00", until: "12:50")
    day.busy(from: "12:00", until: "12:50")
    day.agentRun("ses-site", from: "13:00", until: "13:12")
    if ownInsideAgent {
      day.seen("ses-app-2", folder: "/work/app", at: "08:00")
      day.agentRun("ses-app", from: "11:00", until: "11:30")
      day.inFront("ses-app-2", from: "11:05", until: "11:25")
      day.busy(from: "11:05", until: "11:25")
    } else {
      day.agentRun("ses-app", from: "09:00", until: "09:30")
      day.inFront("ses-app", from: "11:00", until: "11:20")
      day.busy(from: "11:00", until: "11:20")
    }
    return day
  }

  @Test(arguments: [false, true])
  func threeFoldersHaveTheirOwnFiguresInTheOrderOfTheirTime(ownInsideAgent: Bool) {
    let result = threeFolders(ownInsideAgent: ownInsideAgent).result()
    #expect(
      places(result).map { [$0.place: $0.time] } == [
        [.folder("/work/notes"): time(3000, 0)], [.folder("/work/app"): time(1200, 1800)],
        [.folder("/work/website"): time(0, 720)],
      ])
    #expect(result.unassigned == [UnassignedDay(day: Self.firstDay, time: time(4200, 2520))])
  }

  private func decision(_ source: TargetSource) -> TargetDecision {
    TargetDecision(target: .unassigned, automation: false, source: source)
  }

  @Test func aFolderThatARuleDecidedIsASharedFolderWithTheFolderAndNotTheRulesPath() {
    #expect(
      WorkPlace(folder: "/work/shared/app", decision: decision(.folderRule(path: "/work/shared")))
        == .sharedFolder("/work/shared/app"))
  }

  @Test func aFolderThatNoRuleDecidedIsAFolder() {
    #expect(WorkPlace(folder: "/work/app", decision: decision(.none)) == .folder("/work/app"))
  }

  @Test func noFolderIsNoFolderWhateverTheSource() {
    #expect(WorkPlace(folder: nil, decision: decision(.none)) == .noFolder)
    #expect(WorkPlace(folder: nil, decision: decision(.folderRule(path: "/work"))) == .noFolder)
  }

  @Test func aSharedFolderStandsBeforeAFolderWithMoreTime() {
    let place = { (place: WorkPlace, time: UnassignedTime) in
      UnassignedPlace(place: place, time: time, attention: [], agent: [], sessions: [])
    }
    let ordered = UnassignedPlaces.ordered([
      place(.otherApps, time(10, 0)), place(.folder("/work/big"), time(900, 0)), place(.noFolder, time(500, 0)),
      place(.sharedFolder("/work/shared"), time(60, 0)),
    ])
    #expect(ordered.map(\.place) == [.sharedFolder("/work/shared"), .folder("/work/big"), .noFolder, .otherApps])
  }

  @Test func aSubagentsRunIsUnderTheFolderOfItsTopLevelSessionWhateverFolderItWasSeenIn() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    day.seen("ses-child", folder: "/work/x", parent: "ses-a", at: "10:00:10")
    day.agentRun("ses-child", from: "10:01", until: "10:11")
    #expect(figures(day.result()) == [.folder("/work/f"): time(0, 600)])
  }

  @Test func aSessionWithoutAKnownFolderIsNoFolder() {
    var day = DayBuilder()
    day.seen("ses-x", title: "Invented", at: "08:00")
    day.agentRun("ses-x", from: "10:00", until: "10:10")
    #expect(figures(day.result()) == [.noFolder: time(0, 600)])
  }

  @Test func timeAtTheMacWithNoSessionInFrontIsOtherAppsAndHasNoAgentTime() {
    var day = DayBuilder()
    day.busy(from: "10:00", until: "10:05")
    let found = places(day.result())
    #expect(found.map(\.place) == [.otherApps])
    #expect(found.map(\.time) == [time(300, 0)])
    #expect(found.map(\.agent) == [[]])
    #expect(found.map(\.sessions) == [[]])
  }

  private func ignoring(_ folders: [String], clientFolder: String? = nil) -> DayBuilder {
    var day = DayBuilder()
    let clients = clientFolder.map { [client("client-a", folders: [ConfigFolder(path: $0, projectID: nil)])] } ?? []
    day.config = ConfigHistory(versions: [version(1, document(clients, ignoredFolders: folders), from: "2026-01-01")])
    return day
  }

  @Test func aSessionSeenInAnotherFolderInsideATurnStaysUnderTheFolderOfTheTurnsStart() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:45")
    day.seen("ses-a", folder: "/work/g", at: "10:30")
    day.prompt("ses-a", at: "11:00")
    day.agentRun("ses-a", from: "11:00", until: "11:15")
    let result = day.result()
    #expect(figures(result) == [.folder("/work/f"): time(0, 2700), .folder("/work/g"): time(0, 900)])
    #expect(places(result).map(\.agent) == [[range("10:00", "10:45")], [range("11:00", "11:15")]])
  }

  @Test func aSessionsOwnTimeFollowsTheSameTurns() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    day.inFront("ses-a", from: "10:00", until: "10:50")
    day.busy(from: "10:00", until: "10:50")
    day.seen("ses-a", folder: "/work/g", at: "10:30")
    day.prompt("ses-a", at: "11:00")
    day.inFront("ses-a", from: "11:00", until: "11:10")
    day.busy(from: "11:00", until: "11:10")
    let found = places(day.result())
    #expect(found.map(\.place) == [.folder("/work/f"), .folder("/work/g")])
    #expect(attention(found) == [[range("10:00", "10:50")], [range("11:00", "11:10")]])
  }

  @Test func aSessionSeenInAnIgnoredFolderInsideATurnKeepsThatTurnAndIsInNoPlaceFromTheNext() {
    var day = ignoring(["/work/ignored"])
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    day.inFront("ses-a", from: "10:00", until: "11:30")
    day.busy(from: "10:00", until: "10:50")
    day.seen("ses-a", folder: "/work/ignored", at: "10:30")
    day.prompt("ses-a", at: "11:00")
    day.busy(from: "11:00", until: "11:10")
    let found = places(day.result())
    #expect(found.map(\.place) == [.folder("/work/f")])
    #expect(attention(found) == [[range("10:00", "10:50")]])
  }

  @Test func aSessionSeenInAClientsFolderInsideATurnKeepsThatTurnAndIsInNoPlaceFromTheNext() {
    var day = ignoring([], clientFolder: "/work/client")
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    day.inFront("ses-a", from: "10:00", until: "11:30")
    day.busy(from: "10:00", until: "10:50")
    day.seen("ses-a", folder: "/work/client", at: "10:30")
    day.prompt("ses-a", at: "11:00")
    day.busy(from: "11:00", until: "11:10")
    let found = places(day.result())
    #expect(found.map(\.place) == [.folder("/work/f")])
    #expect(attention(found) == [[range("10:00", "10:50")]])
  }

  @Test func aSubagentInAnIgnoredFolderOfASessionNeverSeenIsUnderNoFolderWithItsTopLevelSession() {
    var day = ignoring(["/work/ignored"])
    day.seen("ses-child", folder: "/work/ignored", parent: "ses-unseen", at: "10:00")
    day.agentRun("ses-child", from: "10:00", until: "10:10")
    let found = places(day.result())
    #expect(found.map(\.place) == [.noFolder])
    #expect(
      found.flatMap(\.sessions) == [
        PlaceSession(sessionID: "ses-unseen", time: time(0, 600), attention: [], agent: [range("10:00", "10:10")])
      ])
  }

  private func waitAfterAnIgnoredFolder() -> DayBuilder {
    var day = ignoring(["/work/ignored"])
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    day.seen("ses-child", folder: "/work/f", parent: "ses-a", at: "10:00:10")
    day.inFront("ses-a", from: "10:00", until: "10:40")
    day.busy(from: "10:00", until: "10:11")
    day.agentRun("ses-child", from: "10:00:30", until: "10:30")
    day.seen("ses-a", folder: "/work/ignored", at: "10:10")
    day.prompt("ses-a", at: "10:12", automation: true)
    return day
  }

  @Test func aWaitKeepsThePlaceOfTheAttentionItFollowsPastThePromptOfAnAutomation() {
    let result = waitAfterAnIgnoredFolder().result()
    let wait = result.attention.filter { $0.reason == .attendedWait }
    #expect(wait.map(\.range) == [range("10:11", "10:26")])
    #expect(places(result).map(\.place) == [.folder("/work/f")])
    #expect(attention(places(result)) == [[range("10:00", "10:26")]])
  }

  @Test func aRangeThatBeginsInsideAWaitAndARunGivesThePlaceTheyHaveWithAllOfThem() {
    let result = waitAfterAnIgnoredFolder().result(from: "10:15", until: "10:20")
    #expect(places(result).map(\.place) == [.folder("/work/f")])
    #expect(attention(places(result)) == [[range("10:15", "10:20")]])
    #expect(places(result).map(\.agent) == [[range("10:15", "10:20")]])
  }

  @Test func anEstimatedWaitAsksForItselfAndNotForTheEstimateBeforeIt() {
    var day = DayBuilder()
    day.appRuns = []
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.seen("ses-b", folder: "/work/g", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:30")
    day.prompt("ses-b", at: "10:05")
    day.add(.ownerAsked(requestID: "req-1", type: .form), session: "ses-a", at: "10:08")
    day.add(.ownerAnswered(requestID: "req-1", type: .form), session: "ses-a", at: "10:10")
    let result = day.result()
    let estimated = result.attention.filter { $0.reason == .estimated }
    #expect(estimated.map(\.sessionID) == ["ses-a", "ses-b", "ses-a", "ses-a"])
    let found = places(result)
    #expect(found.map(\.place) == [.folder("/work/f"), .folder("/work/g")])
    #expect(attention(found) == [[range("10:00", "10:05"), range("10:10", "10:28")], [range("10:05", "10:08")]])
  }

  @Test func timeWithAClientTimeOfAnIgnoredTurnAndAnAutomationsRunAreInNoPlace() {
    var day = SampleRules.day()
    day.seen("ses-play", folder: "/work/a/play", at: "08:00")
    day.seen("ses-x", folder: "/elsewhere", at: "08:00")
    day.busy(from: "10:00", until: "10:05")
    day.inFront("ses-a", from: "10:00", until: "10:05")
    day.agentRun("ses-b", from: "11:00", until: "11:10")
    day.agentRun("ses-play", from: "12:00", until: "12:10")
    day.prompt("ses-x", at: "13:00", automation: true)
    day.agentRun("ses-x", from: "13:00", until: "13:30")
    #expect(day.result().places.isEmpty)
  }

  @Test func aFolderWithARuleOnTheDayItsTurnsStartIsNoPlaceAndTheOtherIsAsBefore() {
    var day = DayBuilder()
    day.config = ConfigHistory(versions: [
      version(
        1, document([client("client-a", folders: [ConfigFolder(path: "/work/f", projectID: nil)])]), from: "2026-01-05")
    ])
    day.seen("ses-f", folder: "/work/f", at: "08:00")
    day.seen("ses-g", folder: "/work/g", at: "08:00")
    day.prompt("ses-f", at: "09:59")
    day.prompt("ses-g", at: "09:59")
    day.agentRun("ses-f", from: "10:00", until: "10:10")
    day.agentRun("ses-g", from: "10:00", until: "10:10")
    #expect(figures(day.result()) == [.folder("/work/g"): time(0, 600)])
  }

  @Test func aFolderWhoseRuleStartsLaterIsStillAPlaceForTheTurnsBeforeThatDay() {
    var day = DayBuilder()
    day.config = ConfigHistory(versions: [
      version(
        1, document([client("client-a", folders: [ConfigFolder(path: "/work/f", projectID: nil)])]), from: "2026-01-06")
    ])
    day.seen("ses-f", folder: "/work/f", at: "08:00")
    day.prompt("ses-f", at: "09:59")
    day.agentRun("ses-f", from: "10:00", until: "10:10")
    #expect(figures(day.result()) == [.folder("/work/f"): time(0, 600)])
  }

  @Test func aRunAcrossMidnightIsInTheSamePlaceOnBothDaysAndAQuietDayHasNoPlaceDay() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.agentRun("ses-a", from: "01-08 10:00", until: "01-08 10:10")
    day.agentRun("ses-a", from: "23:30", until: "01-06 00:45")
    let result = day.result()
    #expect(result.places.map(\.day) == ["2026-01-05", "2026-01-06", "2026-01-08"])
    #expect(places(result).map(\.agent) == [[range("23:30", "01-06 00:00")]])
    #expect(places(result, on: "2026-01-06").map(\.agent) == [[range("01-06 00:00", "01-06 00:45")]])
    #expect(places(result, on: "2026-01-06").map(\.place) == [.folder("/work/f")])
  }

  @Test func aTurnThatStartsBeforeMidnightKeepsItsPlaceAfterItAndTheNextTurnIsTheClients() {
    var day = DayBuilder()
    day.config = ConfigHistory(versions: [
      version(
        1, document([client("client-a", folders: [ConfigFolder(path: "/work/f", projectID: nil)])]), from: "2026-01-06")
    ])
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.prompt("ses-a", at: "23:50")
    day.agentRun("ses-a", from: "23:50", until: "01-06 00:30")
    day.inFront("ses-a", from: "23:55", until: "01-06 00:20")
    day.busy(from: "23:55", until: "01-06 00:05")
    day.prompt("ses-a", at: "01-06 00:10")
    day.busy(from: "01-06 00:10", until: "01-06 00:20")
    let result = day.result()
    #expect(places(result).map(\.place) == [.folder("/work/f")])
    #expect(places(result, on: "2026-01-06").map(\.place) == [.folder("/work/f")])
    #expect(places(result, on: "2026-01-06").map(\.agent) == [[range("01-06 00:00", "01-06 00:10")]])
    #expect(attention(places(result, on: "2026-01-06")) == [[range("01-06 00:00", "01-06 00:10")]])
    #expect(attention(places(result)) == [[range("23:55", "01-06 00:00")]])
  }

  @Test func placesOfEqualFiguresAreOrderedByPathAndNoFolderAndOtherAppsAreLast() {
    var day = DayBuilder()
    day.seen("ses-b", folder: "/work/b", at: "08:00")
    day.seen("ses-a", folder: "/work/a", at: "08:00")
    day.seen("ses-n", title: "Invented", at: "08:00")
    for session in ["ses-b", "ses-a", "ses-n"] { day.agentRun(session, from: "10:00", until: "10:10") }
    day.busy(from: "12:00", until: "12:05")
    #expect(
      places(day.result()).map(\.place) == [.folder("/work/a"), .folder("/work/b"), .noFolder, .otherApps])
  }

  @Test func twoTopLevelSessionsInOneFolderAreTwoEntriesTheOneWithMoreTimeFirst() {
    var day = DayBuilder()
    day.seen("ses-short", folder: "/work/f", at: "08:00")
    day.seen("ses-long", folder: "/work/f", at: "08:00")
    day.agentRun("ses-short", from: "10:00", until: "10:10")
    day.agentRun("ses-long", from: "11:00", until: "11:20")
    #expect(
      places(day.result()).flatMap(\.sessions) == [
        PlaceSession(sessionID: "ses-long", time: time(0, 1200), attention: [], agent: [range("11:00", "11:20")]),
        PlaceSession(sessionID: "ses-short", time: time(0, 600), attention: [], agent: [range("10:00", "10:10")]),
      ])
  }

  @Test func aSubagentAddsToItsFamilyOnlyWhereTheParentDoesNotRun() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.seen("ses-child", folder: "/work/f", parent: "ses-a", at: "08:00")
    day.agentRun("ses-a", from: "10:00", until: "10:30")
    day.agentRun("ses-child", from: "10:10", until: "10:20")
    day.agentRun("ses-child", from: "10:40", until: "10:50")
    let found = places(day.result())
    #expect(found.map(\.time) == [time(0, 2400)])
    #expect(
      found.flatMap(\.sessions) == [
        PlaceSession(
          sessionID: "ses-a", time: time(0, 2400), attention: [],
          agent: [range("10:00", "10:30"), range("10:40", "10:50")])
      ])
  }

  @Test func aSessionInTwoFoldersInTwoTurnsIsInBothPlacesWithTheTimeOfEach() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:10")
    day.seen("ses-a", folder: "/work/g", at: "10:20")
    day.prompt("ses-a", at: "11:00")
    day.agentRun("ses-a", from: "11:00", until: "11:15")
    let found = places(day.result())
    #expect(found.map(\.place) == [.folder("/work/g"), .folder("/work/f")])
    #expect(
      found.map(\.sessions) == [
        [PlaceSession(sessionID: "ses-a", time: time(0, 900), attention: [], agent: [range("11:00", "11:15")])],
        [PlaceSession(sessionID: "ses-a", time: time(0, 600), attention: [], agent: [range("10:00", "10:10")])],
      ])
  }

  @Test func aSessionOfTwoFoldersHasInEachOnlyTheRangesThereAlsoBesideAnotherSession() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.seen("ses-b", folder: "/work/g", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:30")
    day.agentRun("ses-b", from: "10:00", until: "10:30")
    day.seen("ses-a", folder: "/work/g", at: "10:35")
    day.prompt("ses-a", at: "10:40")
    day.agentRun("ses-a", from: "10:40", until: "10:50")
    let ofA = places(day.result()).flatMap(\.sessions).filter { $0.sessionID == "ses-a" }
    #expect(ofA.map(\.agent) == [[range("10:40", "10:50")], [range("10:00", "10:30")]])
    #expect(ofA.map(\.time) == [time(0, 600), time(0, 1800)])
  }

  @Test func theRunOfAnAutomationIsNotInTheRangesOfItsSession() {
    var day = DayBuilder()
    for id in ["ses-a", "ses-b"] { day.seen(id, folder: "/work/f", at: "08:00") }
    day.prompt("ses-a", at: "10:00", automation: true)
    day.agentRun("ses-a", from: "10:00", until: "10:30")
    day.agentRun("ses-b", from: "10:00", until: "10:30")
    day.prompt("ses-a", at: "10:40")
    day.agentRun("ses-a", from: "10:40", until: "10:50")
    let ofA = places(day.result()).flatMap(\.sessions).filter { $0.sessionID == "ses-a" }
    #expect(ofA.map(\.agent) == [[range("10:40", "10:50")]] && ofA.map(\.time) == [time(0, 600)])
  }

  @Test func nowNamesTheFolderOfTheSessionInFrontWhenItHasNoClient() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/f", at: "08:00")
    day.busy(from: "10:00", until: "10:10")
    day.inFront("ses-a", from: "10:00", until: "10:10")
    #expect(day.result(now: "10:11").now == .unassigned(.folder("/work/f")))
  }

  @Test func nowIsOtherAppsWithInputAndNoSessionInFront() {
    var day = DayBuilder()
    day.busy(from: "10:00", until: "10:10")
    #expect(day.result(now: "10:11").now == .unassigned(.otherApps))
  }

  @Test func nowIsTheClientWhenThereIsOne() {
    var day = SampleRules.day()
    day.busy(from: "10:00", until: "10:10")
    day.inFront("ses-a", from: "10:00", until: "10:10")
    #expect(day.result(now: "10:11").now == .client(clientID: "client-a", projectID: nil))
  }
}
