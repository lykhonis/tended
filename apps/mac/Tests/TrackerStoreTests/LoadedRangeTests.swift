import Testing
import TrackerCore
import TrackerStore

/// The result for a range that was loaded is that of a calculation over everything stored.
@Suite struct LoadedRangeTests {
  private static let daysAtOnce: UInt64 = 25

  /// A few at once, with a pause after each day, because other tests wait for a turn too.
  @Test(arguments: 0..<8 as Range<UInt64>)
  func whatIsLoadedForARangeGivesTheResultOfEverything(part: UInt64) async throws {
    for seed in (part * Self.daysAtOnce)..<((part + 1) * Self.daysAtOnce) {
      var random = RandomDays(seed: seed)
      let day = random.storedDay()
      let loader = try day.loader()
      for _ in 0..<3 {
        let range = random.range(of: day)
        try expectSame(
          try loader.calculationInput(range: range, now: day.now, config: nil), day.everything(range), seed)
      }
      await Task.yield()
    }
  }

  @Test(arguments: 0..<4 as Range<UInt64>)
  func aDayWithoutWindowRowsLoadsTheRowsItLoadedBefore(part: UInt64) async throws {
    for seed in (part * Self.daysAtOnce)..<((part + 1) * Self.daysAtOnce) {
      var random = RandomDays(seed: seed)
      let day = random.storedDay()
      var withoutWindows = day
      withoutWindows.observations.removeAll { $0.data.kind == .windowFront }
      let (loader, loaderWithout) = (try day.loader(), try withoutWindows.loader())
      for _ in 0..<3 {
        let range = random.range(of: day)
        let loaded = try loader.calculationInput(range: range, now: day.now, config: nil)
        let loadedWithout = try loaderWithout.calculationInput(range: range, now: day.now, config: nil)
        #expect(
          loaded.observations.filter { $0.data.kind != .windowFront } == loadedWithout.observations, "seed \(seed)")
        #expect(Calculation.run(loadedWithout).windows.isEmpty, "seed \(seed)")
      }
      await Task.yield()
    }
  }

  /// Each correction is made after the version that adds its client. So a loaded one never lacks that version.
  @Test(.timeLimit(.minutes(1))) func theConfigurationAndWhatNamesItAreOfOneMoment() async throws {
    let file = try TemporaryDatabase()
    let database = try file.open()
    let configStore = ConfigStore(database: database)
    let append = { @Sendable (number: Int) in
      try configStore.appendConfigVersion(
        source: "", document: SampleConfig.document(rate: "\(number)"), origin: .app, acceptedAt: 1,
        acceptedDay: "2026-01-01", applyFrom: nil, fileSHA256: nil)
    }
    // Reading these takes long enough for a write in between.
    for number in 1...200 { _ = try append(number) }
    let writing = Task.detached {
      for number in 201...350 {
        let version = try append(number)
        try CorrectionStore(database: database).add(
          SampleCorrections.exclude("cor-\(number)", createdAt: Int64(version)))
      }
    }
    let loader = CalculationLoader(database: database)
    var made: Int64 = 0
    while made < 350 {
      let input = try loader.calculationInput(range: TimeRange(start: 0, end: 1), now: 1, config: nil)
      made = input.corrections.last?.createdAt ?? 0
      try #require(Int64(input.config.inForce?.version ?? 0) >= made)
      try Task.checkCancellation()
      await Task.yield()
    }
    try await writing.value
  }

  private func expectSame(_ loaded: CalculationInput, _ everything: CalculationInput, _ seed: UInt64) throws {
    #expect(loaded.config == everything.config)
    #expect(loaded.corrections == everything.corrections)
    let (result, expected) = (Calculation.run(loaded), Calculation.run(everything))
    guard result != expected else { return }
    #expect(result.attention == expected.attention, "seed \(seed)")
    #expect(result.agentRuns == expected.agentRuns, "seed \(seed)")
    #expect(result.clock == expected.clock, "seed \(seed)")
    #expect(result.lines == expected.lines, "seed \(seed)")
    #expect(result.sessions == expected.sessions, "seed \(seed)")
    #expect(result.unassigned == expected.unassigned, "seed \(seed)")
    #expect(result.places == expected.places, "seed \(seed)")
    #expect(result.windows == expected.windows, "seed \(seed)")
    #expect(result.sharedSessions == expected.sharedSessions, "seed \(seed)")
    #expect(result.now == expected.now, "seed \(seed)")
  }
}
