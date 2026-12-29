import Testing
import TrackerCore

@Suite struct SessionInfoTests {
  private func info(_ id: String, _ day: DayBuilder) -> SessionInfo? {
    Facts.sessions(observations: day.observations).first { $0.id == id }
  }

  private func change(_ moment: Moment, _ folder: String) -> FolderChange {
    FolderChange(at: moment.milliseconds, directory: folder)
  }

  @Test func aRenameAndAMoveAreCombined() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/a", title: "First", created: "09:00", at: "09:00")
    day.seen("ses-a", title: "Second", at: "10:00")
    day.seen("ses-a", folder: "/work/b", at: "11:00")
    #expect(
      info("ses-a", day)
        == SessionInfo(
          id: "ses-a", parentID: nil, topLevelID: "ses-a", title: "Second", firstSeenAt: Moment("09:00").milliseconds,
          folders: [change("09:00", "/work/a"), change("11:00", "/work/b")]))
  }

  @Test func ofTwoRowsInOneMomentTheOneWithTheLaterIdentifierIsTheLatest() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/late", title: "Late", at: "09:00", id: "b")
    day.seen("ses-a", folder: "/work/early", title: "Early", at: "09:00", id: "a")
    #expect(info("ses-a", day)?.title == "Late")
    #expect(info("ses-a", day)?.folders == [change("09:00", "/work/early"), change("09:00", "/work/late")])
  }

  @Test func aSessionIsFirstSeenAtItsEarliestCreationOrObservation() {
    var created = DayBuilder()
    created.seen("ses-a", folder: "/work/a", created: "08:00", at: "10:00")
    created.prompt("ses-a", at: "09:00")
    #expect(info("ses-a", created)?.firstSeenAt == Moment("08:00").milliseconds)
    var observed = DayBuilder()
    observed.seen("ses-a", folder: "/work/a", created: "08:00", at: "10:00")
    observed.seen("ses-a", created: "07:30", at: "11:00")
    observed.add(.runAlive, session: "ses-a", at: "07:00")
    #expect(info("ses-a", observed)?.firstSeenAt == Moment("07:00").milliseconds)
  }

  @Test func aSessionKnownOnlyFromAPromptHasNeitherTitleNorFolder() {
    var day = DayBuilder()
    day.prompt("ses-a", at: "09:00")
    day.pin("client-a", at: "09:30")
    #expect(
      Facts.sessions(observations: day.observations) == [
        SessionInfo(
          id: "ses-a", parentID: nil, topLevelID: "ses-a", title: nil, firstSeenAt: Moment("09:00").milliseconds,
          folders: [])
      ])
  }

  @Test func theTopLevelSessionIsTheEndOfTheChainOfParents() {
    var day = DayBuilder()
    day.seen("ses-grandchild", parent: "ses-child", at: "09:02")
    day.seen("ses-child", parent: "ses-top", at: "09:01")
    day.seen("ses-child", title: "No parent named here", at: "09:03")
    day.seen("ses-top", at: "09:00")
    #expect(info("ses-grandchild", day)?.topLevelID == "ses-top")
    #expect(info("ses-grandchild", day)?.parentID == "ses-child")
    #expect(info("ses-child", day)?.topLevelID == "ses-top")
    #expect(info("ses-child", day)?.parentID == "ses-top")
    #expect(info("ses-top", day)?.topLevelID == "ses-top")
  }

  @Test func aParentThatWasNeverSeenIsStillTheTopLevelSession() {
    var day = DayBuilder()
    day.seen("ses-child", parent: "ses-unseen", at: "09:00")
    #expect(Facts.sessions(observations: day.observations).map(\.id) == ["ses-child"])
    #expect(info("ses-child", day)?.topLevelID == "ses-unseen")
  }

  @Test func parentsInACircleHaveOneTopLevelSession() {
    var day = DayBuilder()
    day.seen("ses-c", parent: "ses-b", at: "09:00")
    day.seen("ses-b", parent: "ses-a", at: "09:00")
    day.seen("ses-a", parent: "ses-b", at: "09:00")
    day.seen("ses-self", parent: "ses-self", at: "09:00")
    let topLevelIDs = Facts.sessions(observations: day.observations).map { [$0.id, $0.topLevelID] }
    #expect(
      topLevelIDs == [["ses-a", "ses-a"], ["ses-b", "ses-a"], ["ses-c", "ses-a"], ["ses-self", "ses-self"]])
  }

  @Test func sessionsComeInTheOrderInWhichTheyWereFirstSeen() {
    var day = DayBuilder()
    day.seen("ses-b", at: "10:00")
    day.seen("ses-c", at: "09:00")
    day.seen("ses-a", at: "10:00")
    #expect(Facts.sessions(observations: day.observations).map(\.id) == ["ses-c", "ses-a", "ses-b"])
  }
}
