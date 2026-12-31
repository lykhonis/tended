import Foundation
import Testing
import TrackerCore

@testable import TrackerDevTool

/// What a calculation makes of the sample.
@Suite struct SampleDaysTests {
  private let bench: SampleBench

  init() throws {
    bench = try SampleBench()
  }

  private func days(_ clientID: String, _ category: ClockCategory, in result: CalculationResult) -> Set<LocalDay> {
    Set(result.lines.filter { $0.clientID == clientID && $0.segments.contains { $0.category == category } }.map(\.day))
  }

  // In the afternoon, just after midnight, and a week over which the clock of Berlin changes.
  @Test(arguments: ["2026-01-14T13:20:25Z", "2026-01-13T23:00:20Z", "2026-03-31T10:00:00Z"])
  func theSampleShowsEveryCase(time: String) throws {
    let now = SampleBench.milliseconds(time)
    #expect(bench.run(now: now).result.exitCode == 0)
    let result = try bench.calculate(now: now)

    for client in ["client-a", "client-b"] {
      for category in [ClockCategory.attention, .agent] {
        #expect(days(client, category, in: result).count >= 5, "\(client) \(category)")
      }
    }
    let ofA = result.lines.filter { $0.clientID == "client-a" }
    let ofB = result.lines.filter { $0.clientID == "client-b" }
    #expect(ofA.allSatisfy { $0.attentionAmount != nil && $0.agentAmount != nil } && !ofA.isEmpty)
    #expect(ofB.allSatisfy { $0.attentionAmount == nil && $0.agentAmount == nil } && !ofB.isEmpty)
    #expect(Set(ofA.map(\.projectID)) == [nil, "website"])

    #expect(result.attention.contains { $0.target == .unassigned && $0.range.end - $0.range.start > 1000 })
    #expect(
      result.agentRuns.contains {
        $0.target == .unassigned && !$0.automation && $0.range.end - $0.range.start > 1000
      })
    for reason in [AttentionReason.pin, .estimated, .correction, .sessionInFront, .attendedWait, .elsewhere] {
      #expect(result.attention.contains { $0.reason == reason }, "\(reason)")
    }
    #expect(result.agentRuns.contains { $0.automation })
    let limit = Int64(GlobalSettings.defaults.agentRunLimitSeconds) * 1000
    #expect(result.agentRuns.map { $0.range.end - $0.range.start }.max() == limit)
    guard case .client("client-a", _) = result.now else {
      Issue.record("now is \(result.now)")
      return
    }
  }

  @Test func theFactsAreThoseOfTheSample() {
    let sample = SampleDays(now: SampleBench.now, timeZone: SampleBench.timeZone)
    #expect(SampleDays.days(endingAt: SampleBench.now, timeZone: SampleBench.timeZone).count == 7)
    let identifiers =
      sample.observations.map(\.id) + sample.observations.compactMap(\.sessionID) + sample.corrections.map(\.id)
    #expect(identifiers.allSatisfy { $0.hasPrefix("sample-") })
    #expect(Set(sample.observations.map(\.id)).count == sample.observations.count)
    #expect(sample.observations.allSatisfy { $0.at <= SampleBench.now })
    #expect(sample.corrections.contains { $0.sessionID != nil && $0.startAt == nil })
    #expect(
      sample.observations.contains {
        if case .sessionSeen(let facts) = $0.data { facts.parentID != nil } else { false }
      })

    let inputs = sample.observations.compactMap { observation -> Int64? in
      if case .inputMinute(let at) = observation.data { at } else { nil }
    }.sorted()
    #expect(inputs.last.map { SampleBench.now - $0 < 60_000 } == true)
    let gaps = zip(inputs, inputs.dropFirst()).map { $1 - $0 }
    let idle = Int64(GlobalSettings.defaults.idleAfterSeconds) * 1000
    #expect(gaps.contains { $0 > 60_000 && $0 < idle } && gaps.contains { $0 > idle && $0 < 1_800_000 })

    let runs = Dictionary(grouping: sample.observations, by: \.sessionID)
    let open = runs.values.filter { facts in
      facts.count { $0.data == .runStarted } > facts.count { $0.data.kind == .runEnded }
    }
    #expect(open.count == 1)
  }

  @Test func theSampleWithoutClientsHasTimeWithoutOneOnEachDayOfWork() throws {
    #expect(bench.run(["--without-clients", "--then", "open-app"]).result.exitCode == 0)
    let result = try bench.calculate()
    #expect(result.lines.isEmpty && result.clock.isEmpty && result.agentRuns.contains { !$0.automation })
    #expect(result.attention.allSatisfy { $0.target == .unassigned })
    #expect(result.agentRuns.allSatisfy { $0.target == .unassigned })
    #expect(Set(result.unassigned.map(\.day)).count == 6)
  }

  @Test func theSameMomentGivesTheSameFacts() {
    let first = SampleDays(now: SampleBench.now, timeZone: SampleBench.timeZone)
    let second = SampleDays(now: SampleBench.now, timeZone: SampleBench.timeZone)
    #expect(first.observations == second.observations && first.corrections == second.corrections)
    #expect(first.appRuns == second.appRuns)
  }
}
