/// Local days, looked up for many moments that come in about the order of time.
struct LocalDayLookup {
  struct Part {
    let day: LocalDay
    let range: TimeRange
  }

  private let zones: ZoneHistory
  private var latest: Part?
  /// Of every day that was looked up.
  private(set) var starts: Set<Int64> = []

  init(zones: ZoneHistory) {
    self.zones = zones
  }

  /// The day of the moment, with the stretch of it around the moment.
  mutating func part(at moment: Int64) -> Part {
    if let latest, latest.range.contains(moment) { return latest }
    let day = zones.day(at: moment)
    let range = zones.range(of: day).first { $0.contains(moment) }
    let part = Part(day: day, range: range ?? TimeRange(start: moment, end: .max))
    latest = part
    starts.insert(part.range.start)
    return part
  }

  /// The range cut at local midnight.
  mutating func split(_ range: TimeRange) -> [Part] {
    var parts: [Part] = []
    var start = range.start
    while start < range.end {
      let whole = part(at: start)
      let end = min(whole.range.end, range.end)
      parts.append(Part(day: whole.day, range: TimeRange(start: start, end: end)))
      start = end
    }
    return parts
  }
}
