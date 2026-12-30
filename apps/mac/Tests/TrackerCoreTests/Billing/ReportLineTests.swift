import Foundation
import Testing
import TrackerCore

@Suite struct ReportLineTests {
  private static func shares(_ projects: [String?], _ shares: [String]) -> [ProjectShare] {
    zip(projects, shares).map { ProjectShare(projectID: $0, share: decimal($1), sessionIDs: []) }
  }

  private static let third = String(repeating: "3", count: 38)
  private static let thirds = shares(
    [nil, "app", "website"], ["0." + third, "0." + third, "0." + third.dropLast() + "4"])

  @Test func linesAreOrderedByDayClientAndProject() {
    let clock = SampleClock.build(
      [
        SampleClock.attended("01-06 10:00", "01-06 10:15"),
        SampleClock.attended("10:15", "10:30", SampleClock.on("client-b")),
        SampleClock.attended("10:30", "10:45", SampleClock.on("client-a", "website")),
        SampleClock.attended("10:45", "11:00", SampleClock.on("client-a", "app")),
        SampleClock.attended("11:00", "11:15", SampleClock.on("client-a")),
      ], [])
    let lines = SampleBilling.lines(clock.reversed())
    #expect(
      lines.map { [$0.day, $0.clientID, $0.projectID] } == [
        ["2026-01-05", "client-a", nil], ["2026-01-05", "client-a", "app"], ["2026-01-05", "client-a", "website"],
        ["2026-01-05", "client-b", nil], ["2026-01-06", "client-a", nil],
      ])
  }

  /// 45 min for three projects are exactly 15 min each.
  @Test func aThirdOfATimeThatDividesIsExact() {
    var time = SampleTime()
    time.add(.agent, seconds: 2700, shares: Self.thirds)
    let lines = SampleBilling.lines(time.segments)
    #expect(lines.map(\.agentSeconds) == [900, 900, 900])
    #expect(lines.map(\.agentHours) == [decimal("0.25"), decimal("0.25"), decimal("0.25")])
  }

  /// 540 stretches of 5000 ms are 2700 s, so 15 min for each of three. A third of one stretch is no whole number of
  /// milliseconds; made whole each time, 1667 ms would add up to 2700.54 s and the day would go up to an hour.
  @Test func nothingOfASharedStretchIsLostOrAddedHoweverOftenItIsCut() {
    var time = SampleTime()
    for number in 0..<540 {
      time.add(.agent, milliseconds: 5000, shares: Self.thirds, evidence: ["fact-\(number)"])
    }
    let lines = SampleBilling.lines(time.segments)
    #expect(lines.map(\.agentSeconds) == [900, 900, 900])
    #expect(lines.map(\.agentHours) == [decimal("0.25"), decimal("0.25"), decimal("0.25")])
  }

  /// Half of 900001 ms and half of 899999 ms are 900000 ms, exactly 15 min, and the day is exactly half an hour. Of
  /// the other 15 min the app has 450000.5 ms, made whole 450001, so the hundredth that is left is the app's.
  @Test func twoHalvesOfAMillisecondAreOne() {
    let halves = ["0.5", "0.5"]
    var time = SampleTime()
    time.add(.agent, milliseconds: 900_001, shares: Self.shares([nil, "app"], halves))
    time.add(.agent, milliseconds: 899_999, shares: Self.shares([nil, "website"], halves))
    let lines = SampleBilling.lines(time.segments)
    #expect(lines.map(\.projectID) == [nil, "app", "website"])
    #expect(lines.map(\.agentHours) == [decimal("0.25"), decimal("0.13"), decimal("0.12")])
  }

  /// 1 h of the agent, of which the website has a quarter.
  @Test func sharesNeedNotBeEqual() {
    var time = SampleTime()
    time.add(.agent, seconds: 3600, shares: Self.shares(["app", "website"], ["0.75", "0.25"]))
    #expect(SampleBilling.lines(time.segments).map(\.agentSeconds) == [2700, 900])
  }

  @Test func estimatedTimeIsKeptApartForAttentionAndAgent() throws {
    var time = SampleTime()
    time.add(.attention, seconds: 100)
    time.add(.attention, seconds: 200, basis: .estimated)
    time.add(.attendedWait, seconds: 300, basis: .estimated)
    time.add(.agent, seconds: 400)
    time.add(.agent, seconds: 500, basis: .estimated)
    let line = try #require(SampleBilling.lines(time.segments).first)
    #expect(line.attentionSeconds == 600)
    #expect(line.attendedWaitSeconds == 300)
    #expect(line.estimatedAttentionSeconds == 500)
    #expect(line.agentSeconds == 900)
    #expect(line.estimatedAgentSeconds == 500)
  }

  private func session(_ id: String, parent: String? = nil, title: String?, at moment: Int64) -> SessionInfo {
    SessionInfo(id: id, parentID: parent, topLevelID: parent ?? id, title: title, firstSeenAt: moment, folders: [])
  }

  @Test func aLineNamesItsSegmentsAndTheTitlesOfTheirTopLevelSessions() throws {
    let sessions = [
      session("ses-child", parent: "ses-b", title: "Search", at: 3), session("ses-same", title: "Price list", at: 4),
      session("ses-a", title: "Price list", at: 2), session("ses-b", title: "Month report", at: 1),
      session("ses-none", title: nil, at: 0), session("ses-other", title: "Other", at: 0),
    ]
    var time = SampleTime()
    time.add(.attention, seconds: 60, shares: [ProjectShare(projectID: nil, share: 1, sessionIDs: ["ses-a"])])
    time.add(
      .agent, seconds: 60,
      shares: [ProjectShare(projectID: nil, share: 1, sessionIDs: ["ses-child", "ses-none", "ses-same"])])
    let line = try #require(SampleBilling.lines(time.segments, sessions: sessions).first)
    #expect(line.sessionTitles == ["Month report", "Price list"])
    #expect(line.segments == time.segments)
  }

  @Test func aLineOfSharedTimeHasOnlyTheTitlesOfItsProject() {
    let sessions = [session("ses-a", title: "Login", at: 1), session("ses-b", title: "Start page", at: 2)]
    var time = SampleTime()
    time.add(
      .agent, seconds: 60,
      shares: [
        ProjectShare(projectID: "app", share: decimal("0.5"), sessionIDs: ["ses-a"]),
        ProjectShare(projectID: "website", share: decimal("0.5"), sessionIDs: ["ses-b"]),
      ])
    let lines = SampleBilling.lines(time.segments, sessions: sessions)
    #expect(lines.map(\.sessionTitles) == [["Login"], ["Start page"]])
  }

  @Test func eachProjectNamesOnlyItsOwnSegments() {
    var time = SampleTime()
    time.add(.attention, seconds: 60, shares: Self.shares(["app"], ["1"]))
    time.add(.agent, seconds: 60, shares: Self.shares(["app", "website"], ["0.5", "0.5"]))
    let lines = SampleBilling.lines(time.segments)
    #expect(lines.map(\.segments.count) == [2, 1])
  }

  /// Version 1: 100 EUR and 50 EUR for the agent from 1 January. Version 2: 110 and 55 USD from 10 January. Version 3:
  /// 60 USD for the agent, applied from 5 January, or from 12 January when the owner does not say so.
  private func priceExample(lastFrom day: LocalDay) -> ConfigHistory {
    func priced(_ rate: Rate, _ agentRate: Rate) -> ConfigDocument {
      document([client("client-a", terms(rate, agentRate: agentRate, agentGrouping: .merged))])
    }
    return ConfigHistory(versions: [
      version(1, priced(rate("100"), rate("50")), from: "2026-01-01"),
      version(2, priced(rate("110", "USD"), rate("55", "USD")), from: "2026-01-10"),
      version(3, priced(rate("110", "USD"), rate("60", "USD")), from: day),
    ])
  }

  /// 1 h of attention and half an hour of the agent: 110 + 30 = 140 USD, or 100 + 25 = 125 EUR.
  @Test func bothAmountsOfALineComeFromThePriceOfItsDay() throws {
    let clock = SampleClock.build(
      [SampleClock.attended("01-07 10:00", "01-07 11:00")], [SampleClock.ran("01-07 11:00", "01-07 11:30")])
    let applied = try #require(SampleBilling.lines(clock, priceExample(lastFrom: "2026-01-05")).first)
    #expect(applied.attentionAmount == money("110", "USD"))
    #expect(applied.agentAmount == money("30", "USD"))
    #expect(
      applied.rows == [ReportRow(kind: .merged, hours: decimal("1.5"), rate: nil, amount: money("140", "USD"))])
    let notApplied = try #require(SampleBilling.lines(clock, priceExample(lastFrom: "2026-01-12")).first)
    #expect(notApplied.rows == [ReportRow(kind: .merged, hours: decimal("1.5"), rate: nil, amount: money("125"))])
  }

  @Test func aStoredLineIsReadBackExactly() throws {
    var time = SampleTime()
    time.add(.attention, seconds: 700, shares: Self.thirds)
    time.add(.agent, seconds: 5000, shares: Self.thirds, basis: .estimated)
    let price = terms(rate("1234567890123456.1234"), agentRate: rate("0.3"), roundingStepMinutes: 7)
    let lines = SampleBilling.lines(time.segments, price)
    try #require(lines.count == 3)
    #expect(try JSONDecoder().decode([ReportLine].self, from: JSONEncoder().encode(lines)) == lines)
  }
}
