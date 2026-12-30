import Foundation

public struct ZoneChange: Sendable, Equatable, Codable {
  public let at: Int64
  public let identifier: String

  public init(at: Int64, identifier: String) {
    self.at = at
    self.identifier = identifier
  }
}

/// The time zone at every moment, and with it the local day.
public struct ZoneHistory: Sendable {
  private struct Stretch {
    let range: TimeRange
    let zone: TimeZone
  }

  /// In order, and together all of time.
  private let stretches: [Stretch]

  /// Before the first change, the first change's zone applies; with no change, GMT. A zone the system does not know is
  /// no change, and neither is the zone already in force, which is recorded at every start of the app.
  public init(changes: [ZoneChange]) {
    let known = changes.sorted { ($0.at, $0.identifier) < ($1.at, $1.identifier) }.compactMap { change in
      TimeZone(identifier: change.identifier).map { (at: change.at, zone: $0) }
    }
    let changed = known.prefix(1) + zip(known, known.dropFirst()).filter { $0.zone != $1.zone }.map(\.1)
    let zones = changed.isEmpty ? [.gmt] : changed.map(\.zone)
    let later = changed.dropFirst().map(\.at)
    stretches = zip(zones, zip([.min] + later, later + [.max])).map { zone, ends in
      Stretch(range: TimeRange(start: ends.0, end: ends.1), zone: zone)
    }
  }

  public func day(at moment: Int64) -> LocalDay {
    let zone = stretches.last(atOrBefore: moment, by: \.range.start)?.zone ?? .gmt
    return Self.day(at: moment, in: zone)
  }

  /// The day of the moment in one zone, whatever the changes.
  public static func day(at moment: Int64, in zone: TimeZone) -> LocalDay {
    day(at: Date(milliseconds: moment), in: zone)
  }

  /// Whether the text is a day of the calendar as `YYYY-MM-DD`. Days are compared as texts, so a year has four digits.
  public static func isDay(_ text: String) -> Bool {
    text.utf8.count == 10 && range(of: text, in: .gmt) != nil
  }

  /// The moments that fall on that local day. A day has two ranges when a change of the zone goes back over midnight.
  public func range(of day: LocalDay) -> [TimeRange] {
    stretches.reduce(into: []) { ranges, stretch in
      guard let whole = Self.range(of: day, in: stretch.zone) else { return }
      let start = max(whole.start, stretch.range.start)
      let end = min(whole.end, stretch.range.end)
      guard start < end else { return }
      if let last = ranges.last, last.end == start {
        ranges[ranges.count - 1] = TimeRange(start: last.start, end: end)
      } else {
        ranges.append(TimeRange(start: start, end: end))
      }
    }
  }

  public func range(from first: LocalDay, to last: LocalDay) -> TimeRange? {
    guard let start = range(of: first).first?.start, let end = range(of: last).last?.end else { return nil }
    return TimeRange(start: start, end: end)
  }

  private static func style(in zone: TimeZone) -> Date.ISO8601FormatStyle {
    Date.ISO8601FormatStyle(timeZone: zone).year().month().day()
  }

  private static func day(at date: Date, in zone: TimeZone) -> LocalDay {
    date.formatted(style(in: zone))
  }

  /// Found from its noon, because a day can start after midnight. nil when the zone left the day out.
  private static func range(of day: LocalDay, in zone: TimeZone) -> TimeRange? {
    guard let midnight = try? Date(day, strategy: style(in: .gmt)) else { return nil }
    let noon = midnight.addingTimeInterval(12 * 3600)
    let localNoon = noon.addingTimeInterval(-Double(zone.secondsFromGMT(for: noon)))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    guard Self.day(at: localNoon, in: zone) == day, let whole = calendar.dateInterval(of: .day, for: localNoon) else {
      return nil
    }
    return TimeRange(start: whole.start.milliseconds, end: whole.end.milliseconds)
  }
}

extension Date {
  fileprivate init(milliseconds: Int64) {
    self.init(timeIntervalSince1970: Double(milliseconds) / 1000)
  }

  fileprivate var milliseconds: Int64 {
    Int64((timeIntervalSince1970 * 1000).rounded())
  }
}
