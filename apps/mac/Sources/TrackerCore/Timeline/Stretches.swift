/// What holds at each moment, as ranges in order and without overlaps.
struct Stretches<Value> {
  let stretches: [(range: TimeRange, value: Value)]

  /// Where several of the ranges hold at once, the last given of them counts.
  init(_ layers: [(range: TimeRange, value: Value)]) {
    let ordered = layers.enumerated().filter { $0.element.range.start < $0.element.range.end }
      .sorted { $0.element.range.start < $1.element.range.start }
    let edges = Set(ordered.flatMap { [$0.element.range.start, $0.element.range.end] }).sorted()
    var stretches: [(range: TimeRange, value: Value)] = []
    var open: [(offset: Int, element: (range: TimeRange, value: Value))] = []
    var waiting = ordered[...]
    for (start, end) in zip(edges, edges.dropFirst()) {
      open.removeAll { $0.element.range.end <= start }
      while let next = waiting.first, next.element.range.start <= start {
        // One that a later given one hides until its end never counts again.
        open.removeAll { $0.offset < next.offset && $0.element.range.end <= next.element.range.end }
        open.append(next)
        waiting.removeFirst()
      }
      if let top = open.max(by: { $0.offset < $1.offset }) {
        stretches.append((TimeRange(start: start, end: end), top.element.value))
      }
    }
    self.stretches = stretches
  }

  /// Every moment at which the value can change.
  var edges: [Int64] {
    stretches.flatMap { [$0.range.start, $0.range.end] }
  }

  func value(at moment: Int64) -> Value? {
    stretches.last(atOrBefore: moment, by: \.range.start).flatMap { $0.range.contains(moment) ? $0.value : nil }
  }
}

extension Stretches where Value == Void {
  init(_ ranges: [TimeRange]) {
    self.init(ranges.map { ($0, ()) })
  }

  func contains(_ moment: Int64) -> Bool {
    value(at: moment) != nil
  }
}
