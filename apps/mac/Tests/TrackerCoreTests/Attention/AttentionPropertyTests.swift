import Testing
import TrackerCore

/// Random days, checked against the rules said slot by slot.
@Suite struct AttentionPropertyTests {
  private static let seeds = 0..<150 as Range<UInt64>
  private let whole = RandomAttention.whole

  @Test(arguments: seeds)
  func everyMomentIsWhatTheRulesSay(seed: UInt64) {
    var random = RandomAttention(seed: seed)
    let day = random.day()
    var counted: [Int64: SlotCount.Result] = [:]
    for segment in day.attention(in: whole) {
      let result = SlotCount.Result(
        reason: segment.reason, kind: segment.kind, session: segment.sessionID, target: segment.target,
        basis: segment.basis)
      for moment in stride(from: segment.range.start, to: segment.range.end, by: Int(RandomAttention.slot)) {
        counted[moment] = result
      }
    }
    let expected = SlotCount(day).results()
    let different = Set(expected.keys).union(counted.keys).filter { expected[$0] != counted[$0] }.sorted()
    #expect(
      different.isEmpty,
      "\(different.prefix(3).map { "\(($0 - whole.start) / 1000) s: \(String(describing: counted[$0])), expected \(String(describing: expected[$0]))" })"
    )
  }

  @Test(arguments: seeds)
  func duringEveryWaitTheOwnerIsIdleWithASessionOfItsClientInFront(seed: UInt64) {
    var random = RandomAttention(seed: seed)
    let day = random.day()
    let count = SlotCount(day)
    for wait in day.attention(in: whole) where wait.reason == .attendedWait {
      for moment in stride(from: wait.range.start, to: wait.range.end, by: Int(RandomAttention.slot)) {
        #expect(count.isOnSession(ofTheClientOf: wait.target, wait.sessionID, at: moment))
        #expect(!count.isPresent(at: moment))
      }
    }
  }

  @Test(arguments: seeds)
  func segmentsNeverOverlapAndTheirTotalFitsInAnyRange(seed: UInt64) {
    var random = RandomAttention(seed: seed)
    let day = random.day()
    for range in [whole, random.range(), random.range()] {
      let ranges = day.attention(in: range).map(\.range)
      #expect(ranges.allSatisfy { $0.start < $0.end && range.start <= $0.start && $0.end <= min(range.end, day.now) })
      #expect(zip(ranges, ranges.dropFirst()).allSatisfy { $0.end <= $1.start })
      #expect(ranges.reduce(0) { $0 + $1.end - $1.start } <= range.end - range.start)
    }
  }

  @Test(arguments: seeds)
  func theOrderOfTheInputDoesNotMatter(seed: UInt64) {
    var random = RandomAttention(seed: seed)
    let day = random.day()
    #expect(random.shuffled(day).attention(in: whole) == day.attention(in: whole))
  }

  @Test(arguments: seeds)
  func theEvidenceIsKnownAndNotLaterThanTheSegment(seed: UInt64) {
    var random = RandomAttention(seed: seed)
    let day = random.day()
    let times = Dictionary(day.observations.map { ($0.id, $0.at) }, uniquingKeysWith: { max($0, $1) })
    let corrections = Set(day.corrections.map(\.id))
    for segment in day.attention(in: whole) {
      #expect(!segment.evidence.isEmpty)
      #expect(Set(segment.evidence).count == segment.evidence.count)
      #expect(
        segment.evidence.allSatisfy { id in times[id].map { $0 <= segment.range.start } ?? corrections.contains(id) })
    }
  }

  @Test(arguments: seeds)
  func aRangeGivesThatPartOfTheWholeAlsoWhenOnlyItsPartIsLoaded(seed: UInt64) {
    var random = RandomAttention(seed: seed)
    let day = random.day()
    let all = day.attention(in: whole)
    for part in [random.range(), random.range(), random.range()] {
      let expected = all.compactMap { segment -> AttentionSegment? in
        let start = max(segment.range.start, part.start)
        let end = min(segment.range.end, part.end)
        guard start < end else { return nil }
        return AttentionSegment(
          range: TimeRange(start: start, end: end), kind: segment.kind, sessionID: segment.sessionID,
          target: segment.target, basis: segment.basis, reason: segment.reason, evidence: segment.evidence)
      }
      #expect(day.attention(in: part) == expected)
      #expect(day.with(LoadedPart(day, part).observations).attention(in: part) == expected)
    }
  }
}
