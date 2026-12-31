import Foundation

/// The recorded activity of a day. It is what was seen, not what is billed.
public struct DayActivity: Sendable, Equatable {
  /// The minutes with input in each half hour of the clock, from midnight. In the hour that repeats when the clocks go
  /// back, a half hour can have 60.
  public let minutes: [Int]
  /// When the first and the last of these minutes started, in milliseconds since 1970 in UTC.
  public let firstAt: Int64?
  public let lastAt: Int64?

  public var total: Int { minutes.reduce(0, +) }
}

/// A calendar day in one time zone, divided into the 48 half hours of its clock.
public struct ActivityDay: Sendable {
  public static let halfHours = 48

  public let range: TimeRange
  private let calendar: Calendar

  /// The day that `containing` is in, in milliseconds since 1970 in UTC.
  public init(containing: Int64, timeZone: TimeZone) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let start = calendar.startOfDay(for: Date(milliseconds: containing))
    // Noon exists every day, so the day after it is never skipped or met twice.
    let nextNoon = start.addingTimeInterval(36 * 3600)
    self.calendar = calendar
    range = TimeRange(start: start.milliseconds, end: calendar.startOfDay(for: nextNoon).milliseconds)
  }

  /// `nil` for a moment of another day.
  public func halfHour(at: Int64) -> Int? {
    place(at: at).map { Int($0) }
  }

  public func place(at: Int64) -> Double? {
    guard range.start <= at, at < range.end else { return nil }
    let clock = calendar.dateComponents([.hour, .minute], from: Date(milliseconds: at))
    guard let hour = clock.hour, let minute = clock.minute else { return nil }
    return Double(hour * 2) + Double(minute) / 30
  }

  public func activity(during ranges: [TimeRange]) -> DayActivity {
    activity(
      inputMinutes: ranges.compactMap { $0.intersection(range) }.flatMap { part in
        let first = part.start - part.start % ClockMinute.milliseconds
        return stride(from: first, to: part.end, by: Int(ClockMinute.milliseconds))
      })
  }

  /// `inputMinutes` are the times of `input.minute`, in any order. Those of other days are left out.
  public func activity(inputMinutes: [Int64]) -> DayActivity {
    var counts = Array(repeating: 0, count: Self.halfHours)
    var firstAt: Int64?
    var lastAt: Int64?
    for start in Set(inputMinutes.map { $0 - $0 % ClockMinute.milliseconds }).sorted() {
      guard let halfHour = halfHour(at: start) else { continue }
      counts[halfHour] += 1
      firstAt = firstAt ?? start
      lastAt = start
    }
    return DayActivity(minutes: counts, firstAt: firstAt, lastAt: lastAt)
  }
}
