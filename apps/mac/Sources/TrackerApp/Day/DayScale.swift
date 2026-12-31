import Foundation
import TrackerCore

struct DayScale: Equatable {
  struct Hour: Equatable {
    let fraction: Double
    let label: String
  }

  private static let hoursBetweenLabels = 3
  private static let halfHour = 30 * ClockMinute.milliseconds

  let range: TimeRange

  func fraction(of moment: Int64) -> Double { Double(moment - range.start) / length }

  func moment(at fraction: Double) -> Int64 {
    let minutes = (min(max(fraction, 0), 1) * length / Double(ClockMinute.milliseconds)).rounded()
    return min(range.start + Int64(minutes) * ClockMinute.milliseconds, range.end)
  }

  func range(from one: Double, to other: Double) -> TimeRange {
    let (one, other) = (moment(at: one), moment(at: other))
    let start = min(one, other, range.end - ClockMinute.milliseconds)
    return TimeRange(start: start, end: max(one, other, start + ClockMinute.milliseconds))
  }

  // Counted along the day, because the clock leaves an hour out or repeats one when it changes.
  func hours(_ time: LocalTime) -> [Hour] {
    let calendar = Calendar(identifier: .gregorian).replacing(timeZone: time.timeZone)
    return stride(from: range.start, to: range.end, by: Int(Self.halfHour)).compactMap { moment in
      let clock = calendar.dateComponents([.hour, .minute], from: Date(milliseconds: moment))
      guard let hour = clock.hour, clock.minute == 0, hour.isMultiple(of: Self.hoursBetweenLabels) else { return nil }
      return Hour(fraction: fraction(of: moment), label: time.hour(hour))
    }
  }

  private var length: Double { Double(range.end - range.start) }
}
