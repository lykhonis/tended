import Foundation
import Testing
import TrackerCore

@Suite struct DayFiguresTests {
  private static let nothing = UnassignedTime(attentionSeconds: 0, agentSeconds: 0)

  private func twoDays() -> DayBuilder {
    var day = DayBuilder()
    day.config = ConfigHistory(versions: [
      ConfigVersion(
        version: 1,
        document: ConfigDocument(
          settings: .defaults,
          clients: [
            ConfigClient(
              id: "client-a", name: "Client A", archived: false, terms: .defaults, projects: [],
              folders: [ConfigFolder(path: "/work/a", projectID: nil)], sites: [], apps: [])
          ], ignoredFolders: [], sharedFolders: [], ignoredSites: [], ignoredApps: [], capture: .defaults),
        origin: .file, acceptedAt: 1, appliesFrom: "2026-01-01", undone: false)
    ])
    day.seen("ses-a", folder: "/work/a", at: "08:00")
    day.seen("ses-x", folder: "/play/x", at: "08:00")
    for (session, start, end) in [
      ("ses-a", "09:00", "10:00"), ("ses-x", "10:30", "10:45"), ("ses-a", "01-06 09:00", "01-06 09:30"),
      ("ses-x", "01-06 10:00", "01-06 10:20"),
    ] as [(String, Moment, Moment)] {
      day.agentRun(session, from: start, until: end)
    }
    return day
  }

  private func figures(
    _ day: DayBuilder, from start: Moment = "00:00", until end: Moment = "01-08 00:00", now: Moment
  ) -> DayFigures {
    let input = day.input(from: start, until: end, now: now)
    return DayFigures(ofNowIn: input, result: Calculation.run(input))
  }

  @Test(
    arguments: [("12:00", "2026-01-05", 3600, 900), ("01-06 12:00", "2026-01-06", 1800, 1200)]
      as [(Moment, LocalDay, Int, Int)])
  func theFiguresAreOnlyThoseOfTheDayOfNow(now: Moment, day: LocalDay, client: Int, without: Int) {
    let days = twoDays()
    let figures = figures(days, now: now)
    let result = days.result(until: "01-08 00:00", now: now)
    #expect(figures.day == day)
    #expect(figures.totals == Billing.totals(lines: result.lines.filter { $0.day == day }))
    #expect(figures.totals.map(\.agentHours) == [Decimal(client) / 3600])
    #expect(figures.places == result.places.first { $0.day == day }?.places)
    #expect(figures.places.map(\.place) == [.folder("/play/x")])
    #expect(figures.withoutClient == UnassignedTime(attentionSeconds: 0, agentSeconds: without))
  }

  @Test func aDayWithoutTimeHasNoFigures() {
    let figures = figures(twoDays(), now: "01-07 12:00")
    #expect(figures.day == "2026-01-07" && figures.totals == [] && figures.places == [])
    #expect(figures.withoutClient == Self.nothing)
  }

  @Test func theBoundsAreThoseOfTheWholeDayWhateverTheRange() {
    let figures = figures(twoDays(), from: "11:00", until: "11:30", now: "12:00")
    #expect(figures.bounds == TimeRange(start: Moment("00:00").milliseconds, end: Moment("01-06 00:00").milliseconds))
  }

  @Test(arguments: ["12:00", "01-06 04:59", "01-06 05:00"] as [Moment])
  func theDayAndItsBoundsAreKnownFromTheInputAlone(now: Moment) {
    var day = twoDays()
    day.add(.timezoneChanged(identifier: "GMT"), from: .presence, at: "00:00")
    day.add(.timezoneChanged(identifier: "Etc/GMT+5"), from: .presence, at: "11:00")
    let known = DayFigures.dayOfNow(in: day.input(from: "11:00", until: "11:30", now: now))
    let changeOfDay: Moment = "01-06 05:00"
    let isFirstDay = now.milliseconds < changeOfDay.milliseconds
    #expect(known.day == (isFirstDay ? "2026-01-05" : "2026-01-06"))
    #expect(known.bounds.start == (isFirstDay ? Moment("00:00") : changeOfDay).milliseconds)
    #expect(known.bounds.end == (isFirstDay ? changeOfDay : Moment("01-07 05:00")).milliseconds)
    let figures = figures(day, now: now)
    #expect(figures.day == known.day && figures.bounds == known.bounds)
  }

  @Test func aMomentIsOfTheSameDayFromItsStartToItsEnd() {
    let figures = figures(twoDays(), now: "01-06 12:00")
    let (start, end) = (Moment("01-06 00:00").milliseconds, Moment("01-07 00:00").milliseconds)
    #expect([start - 1, start, end - 1, end].map(figures.isSameDay) == [false, true, true, false])
  }

  @Test func aDayWithAChangeOfTheTimeZoneIsAsLongAsItWasRecorded() {
    var day = twoDays()
    day.add(.timezoneChanged(identifier: "GMT"), from: .presence, at: "00:00")
    day.add(.timezoneChanged(identifier: "Etc/GMT+5"), from: .presence, at: "11:00")
    let bounds = TimeRange(start: Moment("00:00").milliseconds, end: Moment("01-06 05:00").milliseconds)
    #expect(figures(day, now: "12:00").bounds == bounds)
    #expect(figures(day, now: "01-06 04:59").day == "2026-01-05")
    #expect(figures(day, now: "01-06 05:00").day == "2026-01-06")
  }
}
