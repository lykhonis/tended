import Testing
import TrackerCore

@Suite struct EffectiveFactsTests {
  private let imported = ImportRecord(
    range: TimeRange(start: Moment("10:00").milliseconds, end: Moment("12:00").milliseconds), sessionIDs: ["ses-a"])

  private func remaining(_ day: DayBuilder, _ imports: [ImportRecord]) -> [Observation] {
    Facts.effective(observations: day.observations, imports: imports)
  }

  @Test(
    arguments: [
      .promptSent(messageID: "msg", automation: false), .runStarted, .runAlive, .runEnded(outcome: .succeeded),
    ] as [ObservationData])
  func aLiveFactThatTheImportAlsoGivesIsDropped(data: ObservationData) {
    var day = DayBuilder()
    day.add(data, session: "ses-a", at: "11:00")
    #expect(remaining(day, [imported]).isEmpty)
    #expect(remaining(day, []) == day.observations)
  }

  @Test func onlyTheTimeInsideTheRangeIsDropped() {
    var day = DayBuilder()
    for moment in ["09:59:59", "10:00", "11:59:59", "12:00"] as [Moment] {
      day.prompt("ses-a", at: moment)
    }
    #expect(remaining(day, [imported]) == [day.observations[0], day.observations[3]])
  }

  @Test func aSessionTheImportDidNotReturnKeepsItsLiveFacts() {
    var day = DayBuilder()
    day.prompt("ses-deleted", at: "11:00")
    #expect(remaining(day, [imported]) == day.observations)
  }

  @Test func theRangeAndTheSessionMustBeOfOneImport() {
    var day = DayBuilder()
    day.prompt("ses-a", at: "13:00")
    let later = ImportRecord(
      range: TimeRange(start: Moment("12:30").milliseconds, end: Moment("14:00").milliseconds), sessionIDs: ["ses-b"])
    #expect(remaining(day, [imported, later]) == day.observations)
    #expect(remaining(day, [later, imported]) == day.observations)
  }

  @Test func importedFactsAndEveryOtherKindAreKept() {
    var day = DayBuilder()
    day.add(.runStarted, from: .historyImport, session: "ses-a", at: "11:00")
    day.seen("ses-a", folder: "/work/a", at: "11:00")
    day.add(.responseFinished(outputTokens: 5), session: "ses-a", at: "11:00")
    day.add(.ownerAsked(requestID: "req", type: .form), session: "ses-a", at: "11:00")
    day.add(.ownerAnswered(requestID: "req", type: .form), session: "ses-a", at: "11:00")
    day.add(.resultViewed(finishedAt: 1), session: "ses-a", at: "11:00")
    day.add(.viewAlive(instanceID: "tui"), from: .terminal, session: "ses-a", at: "11:00")
    day.add(.sessionRemoved, session: "ses-a", at: "11:00")
    day.pin("client-a", at: "11:00")
    #expect(remaining(day, [imported]) == day.observations)
  }
}
