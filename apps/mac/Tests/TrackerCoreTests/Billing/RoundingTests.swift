import Foundation
import Testing
import TrackerCore

/// Attention, a billed wait and agent time in seconds, and the hours they give.
struct RoundingCase: CustomTestStringConvertible {
  let mode: RoundingMode
  let step: Int
  let attention: Int
  let wait: Int
  let agent: Int
  let attentionHours: String
  let agentHours: String

  init(
    _ mode: RoundingMode, _ step: Int, _ attention: Int, _ wait: Int, _ agent: Int, _ attentionHours: String,
    _ agentHours: String
  ) {
    self.mode = mode
    self.step = step
    self.attention = attention
    self.wait = wait
    self.agent = agent
    self.attentionHours = attentionHours
    self.agentHours = agentHours
  }

  var testDescription: String { "\(mode) \(step): \(attention) + \(wait) + \(agent) s" }
}

@Suite struct RoundingTests {
  private static let cases = [
    // Step 15 is 900 s. Total 3000 s = 50 min, up to 60 = 1 h. Attention 1200 s = 20 min, up to 30 = 0.5 h.
    RoundingCase(.up, 15, 900, 300, 1800, "0.5", "0.5"),
    // 3600 s is 4 steps already. Attention 1800 s is 2 steps already.
    RoundingCase(.up, 15, 1800, 0, 1800, "0.5", "0.5"),
    // One second more is the next step: 3601 s, up to 75 min = 1.25 h. Attention 1801 s, up to 45 min.
    RoundingCase(.up, 15, 1801, 0, 1800, "0.75", "0.5"),
    // Total 1200 s = 20 min, up to 30. Attention 960 s = 16 min, up to 30. Nothing is left for the agent.
    RoundingCase(.up, 15, 960, 0, 240, "0.5", "0"),
    RoundingCase(.up, 15, 0, 0, 1, "0", "0.25"),
    // Step 6 is 360 s. Total 3000 s = 8.33 steps, up to 9 = 54 min = 0.9 h. Attention 1200 s = 3.33, up to 4 = 0.4 h.
    RoundingCase(.up, 6, 900, 300, 1800, "0.4", "0.5"),
    // Total 3000 s = 3.33 steps, to 3 = 45 min. Attention 1200 s = 1.33 steps, to 1 = 15 min.
    RoundingCase(.nearest, 15, 900, 300, 1800, "0.25", "0.5"),
    // 450 s is half a step and goes up. One second less goes down.
    RoundingCase(.nearest, 15, 450, 0, 0, "0.25", "0"),
    RoundingCase(.nearest, 15, 449, 0, 0, "0", "0"),
    // Total 1300 s = 1.44 steps, to 1. Attention 1300 s the same.
    RoundingCase(.nearest, 15, 1300, 0, 0, "0.25", "0"),
    // Total 3000 s = 8.33 steps, to 8 = 0.8 h. Attention 1200 s = 3.33 steps, to 3 = 0.3 h.
    RoundingCase(.nearest, 6, 900, 300, 1800, "0.3", "0.5"),
    // 540 s is 1.5 steps and goes up to 2 = 0.2 h.
    RoundingCase(.nearest, 6, 540, 0, 0, "0.2", "0"),
    // Total 3000 s = 0.8333 h. Attention 1200 s = 0.3333 h. The step does not matter.
    RoundingCase(.none, 15, 900, 300, 1800, "0.33", "0.5"),
    RoundingCase(.none, 6, 900, 300, 1800, "0.33", "0.5"),
    // 18 s is 0.005 h and goes up. 17 s is 0.0047 h.
    RoundingCase(.none, 15, 18, 0, 0, "0.01", "0"),
    RoundingCase(.none, 15, 17, 0, 0, "0", "0"),
    // Total 1010 s = 0.2806 h. Attention 505 s = 0.1403 h. The agent gets the rest, 0.14 h.
    RoundingCase(.none, 15, 505, 0, 505, "0.14", "0.14"),
  ]

  @Test(arguments: cases)
  func theHoursOfALine(_ sample: RoundingCase) throws {
    let lines = SampleBilling.lines(
      SampleTime.time(attention: sample.attention, wait: sample.wait, agent: sample.agent),
      terms(roundingStepMinutes: sample.step, roundingMode: sample.mode))
    let line = try #require(lines.first)
    #expect(lines.count == 1)
    #expect(line.attentionHours == decimal(sample.attentionHours))
    #expect(line.agentHours == decimal(sample.agentHours))
    #expect(line.attentionSeconds == sample.attention + sample.wait)
    #expect(line.attendedWaitSeconds == sample.wait)
    #expect(line.agentSeconds == sample.agent)
  }

  /// Half, a third and the rest of each time on three projects. The day is rounded and not its lines.
  @Test(arguments: cases)
  func theSameDayOnThreeProjectsHasTheSameHours(_ sample: RoundingCase) {
    var time = SampleTime()
    for (category, seconds) in [
      (ClockCategory.attention, sample.attention), (.attendedWait, sample.wait), (.agent, sample.agent),
    ] {
      let milliseconds = Int64(seconds) * 1000
      let parts = [milliseconds / 2, milliseconds / 3, milliseconds - milliseconds / 2 - milliseconds / 3]
      for (project, part) in zip([nil, "app", "website"], parts) {
        time.add(category, milliseconds: part, shares: SampleTime.whole(project))
      }
    }
    let lines = SampleBilling.lines(
      time.segments, terms(roundingStepMinutes: sample.step, roundingMode: sample.mode))
    #expect(lines.count == 3)
    #expect(lines.reduce(0) { $0 + $1.attentionHours } == decimal(sample.attentionHours))
    #expect(lines.reduce(0) { $0 + $1.agentHours } == decimal(sample.agentHours))
  }

  /// Attention of 450 s goes up to 15 min, and the total of 1300 s goes down to the same 15 min.
  @Test func attentionIsNeverMoreThanTheTotal() throws {
    let time = SampleTime.time(attention: 450, agent: 850)
    let line = try #require(SampleBilling.lines(time, terms(roundingMode: .nearest)).first)
    #expect(line.attentionHours == decimal("0.25"))
    #expect(line.agentHours == 0)
  }

  /// 3600.001 s is more than 4 steps, so it goes up to 5. The line still shows 3600 whole seconds.
  @Test func roundingCountsMilliseconds() throws {
    var time = SampleTime()
    time.add(.agent, milliseconds: 3_600_001)
    let line = try #require(SampleBilling.lines(time.segments).first)
    #expect(line.agentHours == decimal("1.25"))
    #expect(line.agentSeconds == 3600)
  }

  @Test func theTotalOfADayIsRoundedOnceAndNotEachSegment() throws {
    var time = SampleTime()
    for _ in 0..<10 { time.add(.agent, seconds: 60) }
    let line = try #require(SampleBilling.lines(time.segments).first)
    #expect(line.agentHours == decimal("0.25"))
  }

  /// Three steps of 5 minutes: 15 min = 0.25 h, of which attention 5 min = 0.0833 h, so 0.08. The rest is the agent's.
  @Test func hoursWithoutAnEndHaveTwoDecimalsAndStillAddUp() throws {
    let time = SampleTime.time(attention: 300, agent: 600)
    let line = try #require(
      SampleBilling.lines(time, terms(rate("90.03"), roundingStepMinutes: 5)).first)
    #expect(line.attentionHours == decimal("0.08"))
    #expect(line.agentHours == decimal("0.17"))
    // 0.08 × 90.03 = 7.2024 and 0.17 × 90.03 = 15.3051.
    #expect(line.attentionAmount == money("7.20"))
    #expect(line.agentAmount == money("15.31"))
  }

  @Test(arguments: [(5, "0.08", "8"), (10, "0.17", "17")])
  func aStepThatIsNoWholeHundredthIsBilledAtItsHours(step: Int, hours: String, amount: String) throws {
    let time = SampleTime.time(attention: step * 60)
    let line = try #require(SampleBilling.lines(time, terms(rate("100"), roundingStepMinutes: step)).first)
    #expect(line.attentionHours == decimal(hours))
    #expect(line.attentionAmount == money(amount))
  }

  @Test func withoutOwnRoundingTheGlobalOneApplies() throws {
    let settings = GlobalSettings.defaults.with(roundingMode: RoundingMode.none)
    let config = ConfigHistory(versions: [
      version(1, document(settings: settings, [client("client-a")]), from: "2026-01-01")
    ])
    let line = try #require(SampleBilling.lines(SampleTime.time(agent: 3000), config).first)
    #expect(line.agentHours == decimal("0.83"))
  }
}
