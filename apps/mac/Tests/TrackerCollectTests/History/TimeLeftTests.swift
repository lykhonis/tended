import Testing

@testable import TrackerCollect

/// The time left of an import: none at first, never more than it was, and none once the pace is not steady.
@Suite struct TimeLeftTests {
  private static func next(_ done: Int, of total: Int, after elapsed: Int64, _ before: TimeLeft = .notYet) -> TimeLeft {
    TimeLeft.next(done: done, total: total, elapsed: elapsed, before: before)
  }

  @Test func noneBeforeTwentySessionsAreDone() {
    #expect(Self.next(19, of: 400, after: 600_000) == .notYet)
  }

  @Test func noneBeforeTenSeconds() {
    #expect(Self.next(20, of: 400, after: 9_999) == .notYet)
    #expect(Self.next(20, of: 400, after: 10_000) != .notYet)
  }

  @Test func theTimeSinceTheFirstSessionIsScaledToTheSessionsLeftInWholeMinutes() {
    #expect(Self.next(100, of: 400, after: 50_000) == .seconds(180))
    #expect(Self.next(100, of: 200, after: 61_000) == .seconds(120))
    #expect(Self.next(100, of: 200, after: 60_000) == .seconds(60))
  }

  @Test func aFigureThatRisesLeavesTheLastOne() {
    #expect(Self.next(100, of: 400, after: 50_000, .seconds(120)) == .seconds(120))
  }

  @Test func aFigureThatFallsIsGiven() {
    #expect(Self.next(100, of: 200, after: 60_000, .seconds(120)) == .seconds(60))
  }

  @Test func aFigureOverTwiceTheLastStopsThem() {
    #expect(Self.next(100, of: 700, after: 50_000, .seconds(120)) == .stopped)
    #expect(Self.next(100, of: 700, after: 50_000, .seconds(150)) == .seconds(150))
  }

  @Test func afterStoppedNothingElseFollows() {
    #expect(Self.next(100, of: 110, after: 50_000, .stopped) == .stopped)
    #expect(Self.next(19, of: 110, after: 50_000, .stopped) == .stopped)
  }

  @Test func theFirstFigureIsGivenWhateverItsSize() {
    #expect(Self.next(20, of: 1_000_000, after: 10_000) == .seconds(500_040))
  }

  @Test(arguments: 0..<200) func figuresAreMinutesNeverRiseAndNothingFollowsStopped(seed: UInt64) {
    var random = SeededGenerator(seed: seed)
    var state = TimeLeft.notYet
    var elapsed: Int64 = 0
    var lastFigure: Int?
    var isStopped = false
    for done in 1...300 {
      elapsed += Int64.random(in: 100...3_000, using: &random)
      let after = TimeLeft.next(done: done, total: 300, elapsed: elapsed, before: state)
      switch after {
      case .notYet: #expect(lastFigure == nil && !isStopped)
      case .seconds(let figure):
        #expect(figure % 60 == 0)
        #expect(!isStopped)
        if let lastFigure { #expect(figure <= lastFigure) }
        lastFigure = figure
      case .stopped: isStopped = true
      }
      if isStopped { #expect(after == .stopped) }
      state = after
    }
  }
}

private struct SeededGenerator: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

  mutating func next() -> UInt64 {
    state = state &+ 0x9E37_79B9_7F4A_7C15
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
    return mixed ^ (mixed >> 31)
  }
}
