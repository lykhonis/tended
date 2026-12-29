import Testing
import TrackerTestSupport

@testable import TrackerCore

@Suite struct RangeOperationsTests {
  private let range = TimeRange(start: 10, end: 20)

  private func ranges(_ ends: (Int64, Int64)...) -> [TimeRange] {
    ends.map { TimeRange(start: $0.0, end: $0.1) }
  }

  @Test func theIntersectionIsWhatBothHaveInCommon() {
    #expect(range.intersection(TimeRange(start: 15, end: 30)) == TimeRange(start: 15, end: 20))
    #expect(range.intersection(TimeRange(start: 0, end: 15)) == TimeRange(start: 10, end: 15))
    #expect(range.intersection(TimeRange(start: 12, end: 18)) == TimeRange(start: 12, end: 18))
    #expect(range.intersection(TimeRange(start: 0, end: .max)) == range)
  }

  @Test func rangesThatTouchOrAreEmptyHaveNothingInCommon() {
    #expect(range.intersection(TimeRange(start: 20, end: 30)) == nil)
    #expect(range.intersection(TimeRange(start: 0, end: 10)) == nil)
    #expect(range.intersection(TimeRange(start: 15, end: 15)) == nil)
    #expect(TimeRange(start: 15, end: 15).intersection(range) == nil)
  }

  @Test func aSplitCutsOnlyInside() {
    #expect(range.split(at: [5, 10, 12, 15, 20, 25]) == ranges((10, 12), (12, 15), (15, 20)))
    #expect(range.split(at: [10, 20]) == [range])
    #expect(range.split(at: []) == [range])
  }

  @Test func removingLeavesWhatNoCutCovers() {
    #expect([range].removing(ranges((12, 14))) == ranges((10, 12), (14, 20)))
    #expect([range].removing(ranges((0, 12), (18, 30))) == ranges((12, 18)))
    #expect(ranges((0, 5), (10, 20)).removing(ranges((3, 12))) == ranges((0, 3), (12, 20)))
    #expect([range].removing([]) == [range])
  }

  @Test func cutsThatTouchOrAreEmptyRemoveNothing() {
    #expect([range].removing(ranges((0, 10), (20, 30), (15, 15))) == [range])
  }

  @Test func rangesThatTouchStayApart() {
    #expect(ranges((0, 10), (10, 20)).removing(ranges((4, 6))) == ranges((0, 4), (6, 10), (10, 20)))
  }

  @Test func cutsMayOverlapAndComeInAnyOrder() {
    #expect([range].removing(ranges((14, 17), (11, 15))) == ranges((10, 11), (17, 20)))
    #expect([range].removing(ranges((12, 18), (14, 15))) == ranges((10, 12), (18, 20)))
  }

  @Test func cutsThatCoverEverythingLeaveNothing() {
    #expect([range].removing([range]).isEmpty)
    #expect([range].removing(ranges((15, 25), (5, 15))).isEmpty)
  }

  @Test func theFirstTimeIsKeptAcrossTheRanges() {
    let two = ranges((0, 10), (20, 30))
    #expect(two.keepingFirst(milliseconds: 15) == ranges((0, 10), (20, 25)))
    #expect(two.keepingFirst(milliseconds: 10) == ranges((0, 10)))
    #expect(two.keepingFirst(milliseconds: 20) == two)
    #expect(two.keepingFirst(milliseconds: 100) == two)
  }

  @Test func aLimitOfZeroKeepsNothing() {
    #expect(ranges((0, 10), (20, 30)).keepingFirst(milliseconds: 0).isEmpty)
  }

  @Test func randomRangesKeepTheMomentsTheyShould() {
    var generator = SeededGenerator(seed: 7)
    func moments(_ ranges: [TimeRange]) -> [Int64] { ranges.flatMap { Array($0.start..<$0.end) } }
    for _ in 0..<500 {
      let ends = (0..<6).map { _ in Int64.random(in: 0..<40, using: &generator) }.sorted()
      let whole = ranges((ends[0], ends[1]), (ends[2], ends[3]), (ends[4], ends[5])).filter { $0.start < $0.end }
      let cuts = (0..<4).map { _ -> TimeRange in
        let start = Int64.random(in: 0..<40, using: &generator)
        return TimeRange(start: start, end: start + Int64.random(in: 0..<12, using: &generator))
      }
      let left = whole.removing(cuts)
      #expect(moments(left) == moments(whole).filter { moment in !cuts.contains { $0.contains(moment) } })
      let limit = Int.random(in: 0..<40, using: &generator)
      #expect(moments(left.keepingFirst(milliseconds: Int64(limit))) == Array(moments(left).prefix(limit)))
    }
  }
}
