import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

/// `presence-example`: client A, 100.1234 EUR, step 15 up. Present 10:00:00 to 10:02:30, 150 s. Waiting for the agent to
/// 10:07:30, 300 s. Reading 2000 tokens, 360 s from the input at 10:02:30, so to 10:08:30, 60 s. Present 10:09 to
/// 10:10, 60 s. Attention 150 + 300 + 60 + 60 = 570 s = 9.5 min, up to 15 = 0.25 h. The agent ran only during the wait.
/// 0.25 × 100.1234 = 25.03085, so 25.03 EUR.
///
/// `shared-repository-…`: a folder of client A, 90 EUR, step 15 up. Client B, 80 EUR, step 6 nearest. The prompt at 09:00
/// starts a run to 10:40, and all of its 100 min are B's in each form: 16.67 steps of 6, to 17 = 102 min = 1.7 h.
/// - `time-range`, 09:00 to 09:30 given to B: attention 30 min = 5 steps = 0.5 h. No wait follows a correction. The agent
///   has 1.7 - 0.5 = 1.2 h. 0.5 × 80 = 40 and 1.2 × 80 = 96 EUR.
/// - `session-range`, the turn given to B: present to 09:02 and a wait of 10 min, 12 min = 2 steps = 0.2 h. The agent has
///   1.7 - 0.2 = 1.5 h. 0.2 × 80 = 16 and 1.5 × 80 = 120 EUR.
/// The next prompt at 11:00 is A's: present 2 min, a wait of 10, and the agent for the last 8 of its 20 min. The total of
/// 20 min goes up to 30, attention of 12 up to 15, the agent has 15. 0.25 × 90 = 22.50 EUR each. The one session worked
/// for both clients, so its title is on no line.
///
/// `cut-runs`: client B without a rate, step 15 up. 09:00 to 10:00 without the wait of its subagent from 09:20 to 09:25,
/// 55 min. 11:00 to 11:30 across a screen lock, 30. 12:00 to 13:00 without the sleep from 12:10 to 12:40, 30. 14:00 to
/// 14:10, where an owner prompt follows an automation in the same millisecond, 10. The automation at 15:00, 0. From
/// 16:00, still running at 16:05, 5. Together 130 min, up to 135 = 2.25 h.
///
/// `app-not-running`: client A's website, 9000.5 JPY, no rounding step, history import only, all of it estimated. Prompt
/// 10:00: a wait of 10 min, the limit, then 3 min. Prompt 10:30: a wait of 1 min, then 3. Attention 17 min = 0.2833 h, so
/// 0.28. The agent has the run from 10:13 to 10:20, 7 min. Together 24 min = 0.4 h, which leaves the agent 0.12 h.
/// 0.28 × 9000.5 = 2520.14 and 0.12 × 9000.5 = 1080.06, so 2520 and 1080 JPY.
///
/// `currency-change`: client A, merged, step 15 up. 4 January at 100 and 50 EUR: attention 50 min, up to 1 h, total 70, up
/// to 75: 1 and 0.25 h, 100 + 12.50 = 112.50 EUR. 7 January at 110 and 60 USD: attention 60 min, total 100, up to 105:
/// 1 and 0.75 h, 110 + 45 = 155 USD.
///
/// `seven-projects`: client A, 100 EUR, step 15 up. One agent minute of 7 projects at once, up to 15 = 0.25 h. The shares
/// have 8571 ms (p1, p3, p5, p7) and 8572 ms (p2, p4, p6), so 3.571 and 3.572 of the 25 hundredths. 7 × 3 = 21, and the 4
/// left go to p2, p4, p6 and p1. 4 × 0.04 + 3 × 0.03 = 0.25 h = 25 EUR.
///
/// `shared-agent-time`: client A, agent 33.3333 EUR, step 6 up. The website runs 09:00 to 10:00, the app 09:20 to 09:50, and
/// a session without a project 09:30 to 09:40. The website has 20 + 5 + 3.33 + 5 + 10 min = 2600 s, the app 5 + 3.33 + 5
/// min = 800 s and the third 3.33 min = 200 s. Together 3600 s = 1 h, a multiple of 6 min already. Of its hundredths the
/// third has 5.56, the app 22.22 and the website 72.22. 5 + 22 + 72 = 99, and the one left goes to the third, which lost
/// most. 0.06 × 33.3333 = 1.999998, 0.22 × 33.3333 = 7.333326 and 0.72 × 33.3333 = 23.999976, so 2.00, 7.33 and 24.00
/// EUR. Client B, without a rate, was pinned for the same hour.
///
/// `three-lines`: client A, 100 EUR, agent 40 EUR, step 15 up. Pinned 09:00 to 09:50 without a project and to 10:10 on the
/// app: 50 and 20 min of attention. The app's agent runs 10:30 to 11:00 and the website's to 11:12: 30 and 12 min. 112 min
/// go up to 120 = 2 h, and the 70 of attention up to 75 = 1.25 h, so the agent has 0.75 h. Attention 50 to 20: 89.29 and
/// 35.71 hundredths, 89 and 35, and the one left goes to the app: 0.89 and 0.36 h = 89 and 36 EUR. Agent 30 to 12: 53.57
/// and 21.43, 53 and 21, and the one left goes to the app: 0.54 and 0.21 h = 21.60 and 8.40 EUR.
@Suite struct GoldenLinesTests {
  private static let days = [
    "across-midnight", "app-not-running", "currency-change", "cut-runs", "left-during-run",
    "other-client-during-run", "presence-example", "seven-projects", "shared-agent-time", "shared-folder",
    "shared-repository-pinned", "shared-repository-session-range", "shared-repository-time-range", "three-lines",
  ]

  private func read<Value: Decodable>(_ type: Value.Type, _ path: String) throws -> Value {
    try JSONDecoder().decode(type, from: Data(contentsOf: Fixtures.url(path)))
  }

  private func result(_ day: String) throws -> CalculationResult {
    Calculation.run(try read(CalculationInput.self, "days/\(day).json"))
  }

  private func lines(_ day: String) throws -> [ReportLine] { try result(day).lines }

  /// Milliseconds on the clock, a segment of several projects given to each by its share, to two decimals.
  private func clock(_ day: String, of clientID: String = "client-a") throws -> [String: Decimal] {
    let exact = try result(day).clock.filter { $0.clientID == clientID }.reduce(into: [String: Decimal]()) {
      times, segment in
      for part in segment.projectShares {
        times["\(part.projectID ?? "-") \(segment.category)", default: 0] +=
          Decimal(segment.range.end - segment.range.start) * part.share
      }
    }
    return exact.mapValues { exact in
      var (exact, rounded) = (exact, Decimal())
      NSDecimalRound(&rounded, &exact, 2, .plain)
      return rounded
    }
  }

  /// A seventh of 60000 ms is 8571.43.
  @Test func sevenProjectsShareOneAgentMinute() throws {
    let projects = (1...7).map { ("p\($0) agent", decimal("8571.43")) }
    #expect(try clock("seven-projects") == Dictionary(uniqueKeysWithValues: projects))
  }

  @Test func threeLinesHaveTheTimesOfTheirDay() throws {
    let minute = Decimal(60_000)
    #expect(
      try clock("three-lines") == [
        "- attention": 50 * minute, "app attention": 20 * minute, "app agent": 30 * minute,
        "website agent": 12 * minute,
      ])
  }

  @Test func afterAPinWithNoSessionInFrontTheRestOfTheRunIsAgentTime() throws {
    let minute = Decimal(60_000)
    #expect(
      try clock("shared-repository-pinned", of: "client-b") == ["- attention": 30 * minute, "- agent": 70 * minute])
    #expect(
      try clock("across-midnight") == [
        "website attention": 20 * minute, "website agent": 40 * minute, "- agent": 30 * minute,
      ])
  }

  @Test func inAnotherAppOnlyTheAgentIsOnTheClock() throws {
    let second = Decimal(1000)
    #expect(
      try clock("left-during-run") == [
        "- attention": 180 * second, "- attendedWait": (480 + 295 + 900) * second,
        "- agent": (125 + 780 + 240) * second,
      ])
  }

  @Test func whileTheOwnerIsOnAnotherClientOnlyTheAgentIsOnTheClock() throws {
    let minute = Decimal(60_000)
    #expect(
      try clock("other-client-during-run") == [
        "- attention": 2 * minute, "- attendedWait": 18 * minute, "- agent": 20 * minute,
      ])
    #expect(
      try clock("other-client-during-run", of: "client-b") == [
        "- attention": 4 * minute, "- attendedWait": 4 * minute,
      ])
  }

  @Test(arguments: days)
  func aDayGivesItsLines(day: String) throws {
    let expected = try read([ReportLine].self, "golden/\(day).json")
    let lines = try lines(day)
    #expect(lines.count == expected.count)
    for (line, expected) in zip(lines, expected) {
      #expect(line == expected)
    }
  }

  @Test(arguments: days)
  func whatWasStoredIsReadBackExactly(day: String) throws {
    let input = try read(CalculationInput.self, "days/\(day).json")
    let result = Calculation.run(input)
    #expect(try JSONDecoder().decode(CalculationInput.self, from: JSONEncoder().encode(input)) == input)
    #expect(try JSONDecoder().decode(CalculationResult.self, from: JSONEncoder().encode(result)) == result)
  }

  @Test(arguments: ["days", "golden"])
  func everyFixtureIsUsed(folder: String) throws {
    let files = try FileManager.default.contentsOfDirectory(atPath: Fixtures.url(folder).path())
    #expect(files.filter { !$0.hasPrefix(".") }.sorted() == Self.days.map { $0 + ".json" })
  }

  /// Client A has 0.25 + 0.25 h and 45 EUR. None of the turn that is B's is on A's line.
  @Test(arguments: [("pinned", "136"), ("time-range", "136"), ("session-range", "136")])
  func aSharedRepositoryHasOneTotalForEachClient(form: String, amount: String) throws {
    let totals = Billing.totals(lines: try lines("shared-repository-\(form)"))
    #expect(totals.map(\.clientID) == ["client-a", "client-b"])
    #expect(totals.map { $0.attentionHours + $0.agentHours } == [decimal("0.5"), decimal("1.7")])
    #expect(totals.map(\.amounts) == [[money("45")], [money(amount)]])
  }

  @Test(arguments: ["pinned", "time-range", "session-range"])
  func theSessionOfASharedRepositoryIsListedWithBothClients(form: String) throws {
    #expect(
      try result("shared-repository-\(form)").sharedSessions == [
        SharedSession(sessionID: "ses-shared", title: "Shared library", clientIDs: ["client-a", "client-b"])
      ])
  }

  /// 1.25 + 1.75 = 3 h, of which 1 + 1 attention and 0.25 + 0.75 agent.
  @Test func aPeriodWithTwoCurrenciesHasTwoAmounts() throws {
    let amounts = [money("112.5"), money("155", "USD")]
    #expect(
      Billing.totals(lines: try lines("currency-change")) == [
        ClientTotal(
          clientID: "client-a", attentionHours: 2, agentHours: 1, estimatedAttentionSeconds: 0,
          estimatedAgentSeconds: 0, rows: [TotalRow(kind: .merged, hours: 3, amounts: amounts)], amounts: amounts)
      ])
  }
}
