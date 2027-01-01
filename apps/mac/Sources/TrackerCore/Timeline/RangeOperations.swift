extension TimeRange {
  /// nil when they have no moment in common.
  func intersection(_ other: TimeRange) -> TimeRange? {
    let common = TimeRange(start: max(start, other.start), end: min(end, other.end))
    return common.start < common.end ? common : nil
  }

  /// Cut at those of the moments, given in order, that lie inside.
  func split(at moments: [Int64]) -> [TimeRange] {
    let inside = moments.filter { start < $0 && $0 < end }
    return zip([start] + inside, inside + [end]).map { TimeRange(start: $0, end: $1) }
  }
}

extension [TimeRange] {
  /// What is left of the ranges, whatever the order of the cuts and also where they overlap.
  func removing(_ cuts: [TimeRange]) -> [TimeRange] {
    let ordered = cuts.sorted { $0.start < $1.start }
    return flatMap { range -> [TimeRange] in
      var left: [TimeRange] = []
      var start = range.start
      for removed in ordered.compactMap(range.intersection) {
        if start < removed.start { left.append(TimeRange(start: start, end: removed.start)) }
        start = Swift.max(start, removed.end)
      }
      if start < range.end { left.append(TimeRange(start: start, end: range.end)) }
      return left
    }
  }

  var totalMilliseconds: Int64 { reduce(0) { $0 + $1.end - $1.start } }

  /// In order; ranges that overlap or touch are one.
  public func united() -> [TimeRange] {
    sorted { $0.start < $1.start }.reduce(into: []) { united, range in
      if let last = united.last, range.start <= last.end {
        united[united.count - 1] = TimeRange(start: last.start, end: Swift.max(last.end, range.end))
      } else {
        united.append(range)
      }
    }
  }

  /// The first ranges, in their order, up to that much time in all.
  func keepingFirst(milliseconds: Int64) -> [TimeRange] {
    var left = milliseconds
    return compactMap { range in
      let kept = range.intersection(TimeRange(start: range.start, end: range.start + left))
      left -= kept.map { $0.end - $0.start } ?? 0
      return kept
    }
  }
}

extension Array {
  /// The numbered elements whose time is after the moment. They are in the order of their times.
  func after<Value>(_ moment: Int64, by time: (Value) -> Int64) -> ArraySlice<Element>
  where Element == (offset: Int, element: Value) {
    dropFirst((last(atOrBefore: moment) { time($0.element) }?.offset ?? -1) + 1)
  }
}
