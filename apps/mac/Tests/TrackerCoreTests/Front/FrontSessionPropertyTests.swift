import Testing
import TrackerCore

@Suite struct FrontSessionPropertyTests {
  private enum Expected: Equatable {
    case session(String)
    case none
  }

  private static let seeds = 0..<150 as Range<UInt64>
  private static let momentsPerSeed = 24

  @Test func theSessionInFrontIsWhatTheAttentionHadOnlyKnowingWhatCameBefore() {
    var named = 0
    var none = 0
    for seed in Self.seeds {
      var random = RandomAttention(seed: seed)
      let day = random.day()
      let input = CalculationInput(
        observations: day.observations, imports: [], appRuns: day.appRuns, corrections: day.corrections,
        config: day.config, range: RandomAttention.whole, now: day.now)
      for moment in Self.moments(seed: seed) {
        guard let expected = Self.expected(in: day, at: moment) else { continue }
        switch expected {
        case .session: named += 1
        case .none: none += 1
        }
        let sessionID = Calculation.sessionInFront(input, ownerTurnedAt: moment)?.sessionID
        #expect(
          sessionID.map(Expected.session) ?? .none == expected,
          "seed \(seed), \((moment - RandomAttention.whole.start) / 1000) s")
      }
    }
    #expect(named > 0)
    #expect(none > 0)
  }

  private static func moments(seed: UInt64) -> [Int64] {
    let first = Int64(seed % 30)
    return (0..<Int64(momentsPerSeed)).map {
      RandomAttention.whole.start + (first + $0 * 30) * RandomAttention.slot + 1
    }
  }

  private static func expected(in day: AttentionDay, at moment: Int64) -> Expected? {
    let known = day.observations.filter { $0.at <= moment }
    guard !known.contains(where: { $0.data.isLossOfFocus && $0.at >= moment - 2000 }) else { return nil }
    let alone = AttentionDay(
      observations: known, appRuns: day.appRuns, corrections: day.corrections, config: day.config, now: moment + 1)
    let segment = alone.attention(in: RandomAttention.whole).first {
      $0.range.start <= moment && moment < $0.range.end
    }
    switch segment?.reason {
    case .sessionInFront:
      return segment?.sessionID.flatMap { id in alone.sessions.first { $0.id == id }?.topLevelID }.map(Expected.session)
    case .elsewhere:
      return Expected.none
    default:
      return nil
    }
  }
}

extension ObservationData {
  fileprivate var isLossOfFocus: Bool {
    if case .viewChanged(_, .notFocused) = self { true } else { false }
  }
}
