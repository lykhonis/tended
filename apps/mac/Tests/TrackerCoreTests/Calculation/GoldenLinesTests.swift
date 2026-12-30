import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

/// The lines of each fixture day were calculated by hand, as written here, and not taken from the code.
///
/// `presence-example`: client A, 100.1234 EUR, step 15 up. Present 10:00:00 to 10:02:30, 150 s. Waiting for the agent to
/// 10:07:30, 300 s. Reading 2000 tokens, 360 s from the input at 10:02:30, so to 10:08:30, 60 s. Present 10:09 to
/// 10:10, 60 s. Attention 150 + 300 + 60 + 60 = 570 s = 9.5 min, up to 15 = 0.25 h. The agent ran only during the wait.
/// 0.25 × 100.1234 = 25.03085, so 25.03 EUR.
///
/// `shared-repository-…`: a folder of client A, 90 EUR, step 15 up. Client B, 80 EUR, step 6 nearest. The prompt at 09:00
/// starts a run to 10:40, and all of its 100 min are B's in each form: 16.67 steps of 6, to 17 = 102 min = 1.7 h.
/// - `pinned` from 09:00 to 09:30: attention 30 min and a wait of 10, together 6.67 steps, to 7 = 0.7 h. The agent has
///   1.7 - 0.7 = 1 h. 0.7 × 80 = 56 and 1 × 80 = 80 EUR.
/// - `time-range`, 09:00 to 09:30 given to B: attention 30 min = 5 steps = 0.5 h. No wait follows a correction. The agent
///   has 1.7 - 0.5 = 1.2 h. 0.5 × 80 = 40 and 1.2 × 80 = 96 EUR.
/// - `session-range`, the turn given to B: present to 09:02 and a wait of 10 min, 12 min = 2 steps = 0.2 h. The agent has
///   1.7 - 0.2 = 1.5 h. 0.2 × 80 = 16 and 1.5 × 80 = 120 EUR.
/// The next prompt at 11:00 is A's: present 2 min, a wait of 10, and the agent for the last 8 of its 20 min. The total of
/// 20 min goes up to 30, attention of 12 up to 15, the agent has 15. 0.25 × 90 = 22.50 EUR each.
///
/// `across-midnight`: 6 January in Berlin, from 23:00 to 23:00 in UTC. Client A, 120 EUR, agent 45.50 EUR, merged, step 15
/// nearest. A pin on the website from the evening before to 00:20 local time gives 20 min of attention, then a wait of 10
/// min, and the run to 01:00 gives the agent 30 min: 60 + 22.75 = 82.75 EUR for 1 h. The run from 23:30 to 00:45 is not
/// pinned, so it has no project, and only its 30 min before midnight count: 22.75 EUR.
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
/// `shared-agent-time`: client A, agent 33.3333 EUR, step 6 up. The website runs 09:00 to 10:00, the app 09:20 to 09:50, and
/// a session without a project 09:30 to 09:40. The website has 20 + 5 + 3.33 + 5 + 10 min = 2600 s, up to 48 min = 0.8 h
/// = 26.66664, so 26.67 EUR. The app has 5 + 3.33 + 5 min = 800 s, up to 18 = 0.3 h = 9.99999, so 10.00 EUR. The third has
/// 3.33 min = 200 s, up to 6 = 0.1 h = 3.33 EUR. Together 3600 s. Client B, without a rate, was pinned for the same hour.
@Suite struct GoldenLinesTests {
  private static let days = [
    "across-midnight", "app-not-running", "currency-change", "cut-runs", "presence-example", "shared-agent-time",
    "shared-repository-pinned", "shared-repository-session-range", "shared-repository-time-range",
  ]

  private func read<Value: Decodable>(_ type: Value.Type, _ path: String) throws -> Value {
    try JSONDecoder().decode(type, from: Data(contentsOf: Fixtures.url(path)))
  }

  private func lines(_ day: String) throws -> [ReportLine] {
    Calculation.run(try read(CalculationInput.self, "days/\(day).json")).lines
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
