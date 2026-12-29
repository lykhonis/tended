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
    cuts.reduce(self) { ranges, cut in
      ranges.flatMap { range -> [TimeRange] in
        guard let removed = range.intersection(cut) else { return [range] }
        return [
          TimeRange(start: range.start, end: removed.start), TimeRange(start: removed.end, end: range.end),
        ].filter { $0.start < $0.end }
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
