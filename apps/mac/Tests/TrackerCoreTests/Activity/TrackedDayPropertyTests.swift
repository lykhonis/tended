import Foundation
import Testing
import TrackerTestSupport

@testable import TrackerCore

@Suite struct TrackedDayPropertyTests {
  private static let fixtureDays = [
    "across-midnight", "app-not-running", "currency-change", "cut-runs", "left-during-run",
    "other-client-during-run", "presence-example", "seven-projects", "shared-agent-time", "shared-folder",
    "shared-repository-pinned", "shared-repository-session-range", "shared-repository-time-range", "three-lines",
  ]

  @Test(arguments: fixtureDays)
  func theBarCoversTheHoursOfEveryFixture(name: String) throws {
    let input = try JSONDecoder().decode(
      CalculationInput.self, from: Data(contentsOf: Fixtures.url("days/\(name).json")))
    let zone = input.observations.inOrder().lazy.compactMap { observation -> String? in
      guard case .timezoneChanged(let identifier) = observation.data else { return nil }
      return identifier
    }.first.flatMap { TimeZone(identifier: $0) }
    let problems = BarAgainstHours(input, zone: zone ?? .gmt).problems()
    #expect(problems.isEmpty, "\(name): \(problems)")
  }

  @Test(arguments: 0..<200 as Range<UInt64>)
  func theBarCoversTheHoursOfARandomDay(seed: UInt64) {
    var random = RandomTrackedHistory(seed: seed)
    let problems = BarAgainstHours(random.input(), zone: .gmt).problems()
    #expect(problems.isEmpty, "seed \(seed): \(problems)")
  }

  @Test func theRandomDaysHaveAgentRunsToCompare() {
    var compared = 0
    for seed in 0..<200 as Range<UInt64> {
      var random = RandomTrackedHistory(seed: seed)
      compared += Calculation.run(random.input()).agentRuns.count
    }
    #expect(compared > 0)
  }
}

private struct BarAgainstHours {
  private let input: CalculationInput
  private let zone: TimeZone

  init(_ input: CalculationInput, zone: TimeZone) {
    self.input = input
    self.zone = zone
  }

  func problems() -> [String] {
    let runs = Calculation.run(input).agentRuns
    let topLevelIDs = Facts.sessions(observations: input.observations).topLevelIDs
    let families = Dictionary(grouping: runs) { topLevelIDs[$0.sessionID] ?? $0.sessionID }
    return daysTouched(by: runs).flatMap { day -> [String] in
      let tracked = day.tracked(
        observations: input.observations, imports: input.imports, eventLimit: 0, now: input.now)
      return tracked.sessions.flatMap { session -> [String] in
        let covered = coveredMilliseconds(in: day, by: families[session.id] ?? [])
        return covered.enumerated().compactMap { index, milliseconds in
          let bar = Int64(session.activity.minutes[index]) * 60_000
          return milliseconds > bar ? "\(session.id) half hour \(index): \(milliseconds) ms over \(bar) ms" : nil
        }
      }
    }
  }

  private func daysTouched(by runs: [AgentRun]) -> [ActivityDay] {
    var days: [ActivityDay] = []
    for run in runs {
      var day = ActivityDay(containing: run.range.start, timeZone: zone)
      while day.range.start < run.range.end {
        if !days.contains(where: { $0.range == day.range }) { days.append(day) }
        day = ActivityDay(containing: day.range.end, timeZone: zone)
      }
    }
    return days
  }

  private func coveredMilliseconds(in day: ActivityDay, by runs: [AgentRun]) -> [Int64] {
    var covered = Array(repeating: Int64(0), count: ActivityDay.halfHours)
    for range in runs.map(\.range).united().compactMap({ $0.intersection(day.range) }) {
      let first = range.start - range.start % ClockMinute.milliseconds
      for minute in stride(from: first, to: range.end, by: Int(ClockMinute.milliseconds)) {
        guard let part = range.intersection(TimeRange(start: minute, end: minute + ClockMinute.milliseconds)),
          let halfHour = day.halfHour(at: minute)
        else { continue }
        covered[halfHour] += part.end - part.start
      }
    }
    return covered
  }
}

private struct RandomTrackedHistory {
  private static let first = Moment("01-05 20:00").milliseconds
  private static let last = Moment("01-07 04:00").milliseconds
  private static let whole = TimeRange(start: first, end: last)

  private var random: RandomConfigs<SeededGenerator>

  init(seed: UInt64) {
    random = RandomConfigs(generator: SeededGenerator(seed: seed))
  }

  mutating func input() -> CalculationInput {
    let limit = random.integer(60...86_400)
    var observations: [Observation] = []
    var returned: Set<String> = []
    for number in 1...random.integer(1...6) {
      let session = "ses-\(number)"
      observations += sessionHistory(session, parent: nil, number: observations.count)
      if random.chance(40) {
        observations += sessionHistory("\(session)-sub", parent: session, number: observations.count)
      }
      if random.chance(40) { returned.insert(session) }
    }
    if random.chance(50) { observations += sleep(number: observations.count) }
    let records = importRecords(returning: returned)
    observations += records.flatMap { importedWork($0, number: observations.count) }
    return CalculationInput(
      observations: observations, imports: records,
      appRuns: [DayBuilder.run(from: "01-05 00:00", stopped: "01-31 00:00")],
      corrections: [],
      config: ConfigHistory(versions: [
        version(1, document(settings: .limitingRuns(to: limit), SampleRules.rules.clients), from: "2026-01-01")
      ]), range: Self.whole, now: Self.last + 60_000)
  }

  private mutating func moment() -> Int64 {
    Self.first + Int64(random.integer(0...(32 * 3600 - 1))) * 1000
  }

  private mutating func observation(
    _ data: ObservationData, session: String?, at time: Int64, source: ObservationSource = .server, number: Int
  ) -> Observation {
    Observation(
      id: "id-\(number)-\(time)-\(data.kind.rawValue)", source: source, at: time, sessionID: session, data: data)
  }

  private mutating func sessionHistory(_ session: String, parent: String?, number: Int) -> [Observation] {
    var made = [
      observation(
        .sessionSeen(SessionFacts(directory: "/work/a", parentID: parent)), session: session, at: Self.first,
        number: number)
    ]
    for _ in 0..<random.integer(1...4) {
      let start = moment()
      made.append(observation(.runStarted, session: session, at: start, number: number + made.count))
      let end = start + Int64(random.integer(60...(6 * 3600))) * 1000
      if random.chance(25) { continue }
      made.append(
        observation(.runEnded(outcome: .succeeded), session: session, at: end, number: number + made.count))
      if random.chance(40) {
        let asked = start + Int64(random.integer(1...max(1, Int((end - start) / 1000 - 1)))) * 1000
        let request = "req-\(made.count)"
        made.append(
          observation(
            .ownerAsked(requestID: request, type: .form), session: session, at: asked, number: number + made.count))
        if random.chance(70) {
          let answered = asked + Int64(random.integer(1...3600)) * 1000
          made.append(
            observation(
              .ownerAnswered(requestID: request, type: .form), session: session, at: answered,
              number: number + made.count))
        }
      }
      if random.chance(30), parent == nil {
        made.append(
          observation(
            .promptSent(messageID: "msg-\(made.count)", automation: random.chance(30)), session: session, at: start,
            number: number + made.count))
      }
    }
    return made
  }

  private mutating func sleep(number: Int) -> [Observation] {
    let slept = moment()
    return [
      observation(.systemSlept, session: nil, at: slept, source: .presence, number: number),
      observation(
        .systemWoke, session: nil, at: slept + Int64(random.integer(60...7200)) * 1000, source: .presence,
        number: number + 1),
    ]
  }

  private mutating func importRecords(returning sessions: Set<String>) -> [ImportRecord] {
    guard !sessions.isEmpty else { return [] }
    let start = moment()
    let end = start + Int64(random.integer(3600...(8 * 3600))) * 1000
    return [ImportRecord(range: TimeRange(start: start, end: end), sessionIDs: sessions)]
  }

  private mutating func importedWork(_ record: ImportRecord, number: Int) -> [Observation] {
    record.sessionIDs.sorted().flatMap { session -> [Observation] in
      let start = record.range.start + Int64(random.integer(0...600)) * 1000
      let end = min(record.range.end, start + Int64(random.integer(60...3600)) * 1000)
      return [
        observation(.runStarted, session: session, at: start, source: .historyImport, number: number),
        observation(.runEnded(outcome: .succeeded), session: session, at: end, source: .historyImport, number: number),
      ]
    }
  }
}
