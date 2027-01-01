import Testing

@testable import TrackerCore

@Suite struct PlacesPropertyTests {
  private static let seeds = 0..<150 as Range<UInt64>
  private let whole = RandomAttention.whole

  private struct Case {
    let day: AttentionDay
    let result: CalculationResult
  }

  private func made(seed: UInt64) -> Case {
    var random = RandomBilling(seed: seed)
    let day = random.day()
    let result = Calculation.run(
      CalculationInput(
        observations: day.observations, imports: [], appRuns: day.appRuns, corrections: day.corrections,
        config: day.config, range: whole, now: day.now))
    return Case(day: day, result: result)
  }

  private func milliseconds(_ ranges: [TimeRange]) -> Int64 {
    ranges.reduce(0) { $0 + $1.end - $1.start }
  }

  private func seconds(_ time: UnassignedTime) -> (own: Int, agent: Int) {
    (time.attentionSeconds, time.agentSeconds)
  }

  @Test(arguments: seeds)
  func theOwnRangesOfThePlacesAreTheAttentionWithoutAClientAndNeverOverlap(seed: UInt64) {
    let made = made(seed: seed)
    let selected = Dictionary(
      grouping: made.result.attention.filter(\.isWithoutClient), by: { made.day.zones.day(at: $0.range.start) }
    ).mapValues { milliseconds($0.map(\.range)) }
    let placed = Dictionary(
      uniqueKeysWithValues: made.result.places.map { day in
        (day.day, milliseconds(day.places.flatMap(\.attention)))
      }
    ).filter { $0.value > 0 }
    #expect(placed == selected, "seed \(seed)")
    for day in made.result.places {
      let own = day.places.flatMap(\.attention).sorted { $0.start < $1.start }
      #expect(zip(own, own.dropFirst()).allSatisfy { $0.end <= $1.start }, "seed \(seed)")
    }
  }

  @Test(arguments: seeds)
  func theAgentRangesOfThePlacesLaidOverEachOtherAreTheAgentTimeOfTheDay(seed: UInt64) throws {
    let made = made(seed: seed)
    let unassigned = Dictionary(uniqueKeysWithValues: made.result.unassigned.map { ($0.day, $0.time) })
    #expect(Set(made.result.places.map(\.day)) == Set(unassigned.keys), "seed \(seed)")
    for day in made.result.places {
      let time = try #require(unassigned[day.day])
      let together = milliseconds(day.places.flatMap(\.agent).united())
      #expect(Int(together / 1000) == time.agentSeconds, "seed \(seed)")
      for place in day.places {
        #expect(place.time.agentSeconds <= time.agentSeconds, "seed \(seed)")
        #expect(!place.attention.isEmpty || !place.agent.isEmpty, "seed \(seed)")
      }
    }
  }

  @Test(arguments: seeds)
  func theSecondsOfThePlacesAndOfTheirSessionsAddUpToLessByFewerSecondsThanThereAreRows(seed: UInt64) throws {
    let made = made(seed: seed)
    let unassigned = Dictionary(uniqueKeysWithValues: made.result.unassigned.map { ($0.day, $0.time) })
    for day in made.result.places {
      let time = try #require(unassigned[day.day])
      let placed = day.places.reduce(0) { $0 + $1.time.attentionSeconds }
      #expect(placed <= time.attentionSeconds, "seed \(seed)")
      #expect(time.attentionSeconds - placed < max(day.places.count, 1), "seed \(seed)")
      for place in day.places where place.place != .otherApps {
        let sessions = place.sessions.reduce(0) { $0 + $1.time.attentionSeconds }
        #expect(sessions <= place.time.attentionSeconds, "seed \(seed)")
        #expect(place.time.attentionSeconds - sessions < max(place.sessions.count, 1), "seed \(seed)")
        #expect(place.sessions.allSatisfy { $0.time.agentSeconds <= place.time.agentSeconds }, "seed \(seed)")
      }
    }
  }

  @Test(arguments: seeds)
  func theRangesOfASessionAreItsTimeAndLieInThoseOfItsPlace(seed: UInt64) {
    for place in made(seed: seed).result.places.flatMap(\.places) {
      for session in place.sessions {
        let drawn = (own: milliseconds(session.attention.united()), agent: milliseconds(session.agent.united()))
        #expect(Int(drawn.own / 1000) == session.time.attentionSeconds, "seed \(seed)")
        #expect(Int(drawn.agent / 1000) == session.time.agentSeconds, "seed \(seed)")
        #expect(session.attention.removing(place.attention).isEmpty, "seed \(seed)")
        #expect(session.agent.removing(place.agent).isEmpty, "seed \(seed)")
      }
    }
  }

  @Test(arguments: seeds)
  func everyFolderThatIsAPlaceDecidedATurnWithoutAClientAndNoRuleHadAnswered(seed: UInt64) {
    let made = made(seed: seed)
    let day = made.day
    let topLevelIDs = Set(day.sessions.map(\.topLevelID))
    let withoutClient = topLevelIDs.flatMap { topLevelID in
      day.targets.turnBoundaries(topLevelID: topLevelID).compactMap { start -> (folder: String, start: Int64)? in
        guard day.targets.decision(sessionID: topLevelID, at: start).target == .unassigned,
          let folder = day.targets.folder(sessionID: topLevelID, at: start)
        else { return nil }
        return (folder, start)
      }
    }
    let placed = Set(
      made.result.places.flatMap(\.places).compactMap { place -> String? in
        switch place.place {
        case .folder(let folder), .sharedFolder(let folder): folder
        case .noFolder, .otherApps: nil
        }
      })
    #expect(placed.isSubset(of: Set(withoutClient.map(\.folder))), "seed \(seed)")
    for turn in withoutClient {
      #expect(day.config.rule(folder: turn.folder, on: day.zones.day(at: turn.start)) == nil, "seed \(seed)")
    }
  }
}
