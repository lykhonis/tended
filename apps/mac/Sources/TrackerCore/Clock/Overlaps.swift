/// Everything that holds at each moment, as ranges in order and without overlaps. Where only the last given counts, use
/// `Stretches`.
struct Overlaps<Value> {
  let stretches: [(range: TimeRange, values: [Value])]

  init(_ layers: [(range: TimeRange, value: Value)]) {
    var waiting = layers.filter { $0.range.start < $0.range.end }.sorted { $0.range.start < $1.range.start }[...]
    let edges = Set(waiting.flatMap { [$0.range.start, $0.range.end] }).sorted()
    var open: [(range: TimeRange, value: Value)] = []
    stretches = zip(edges, edges.dropFirst()).compactMap { start, end in
      open.removeAll { $0.range.end <= start }
      let started = waiting.prefix { $0.range.start <= start }
      waiting = waiting.dropFirst(started.count)
      open += started
      return open.isEmpty ? nil : (TimeRange(start: start, end: end), open.map(\.value))
    }
  }
}
