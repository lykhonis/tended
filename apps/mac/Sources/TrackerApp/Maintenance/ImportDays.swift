import Foundation
import TrackerCore

struct ImportDays {
  private enum Field { case from, to }

  private static let proposed = 7

  let zone: TimeZone
  private(set) var first: ActivityDay
  private(set) var last: ActivityDay
  private let latest: ActivityDay
  private(set) var corrections = 0
  private var unseen: Set<Field> = []

  init(upTo now: Int64, in zone: TimeZone) {
    self.zone = TimeZone(identifier: zone.identifier) ?? zone
    let today = ActivityDay(containing: now, timeZone: self.zone)
    (latest, last) = (today, today)
    first = (1..<Self.proposed).reduce(today) { [zone = self.zone] day, _ in
      ActivityDay(containing: day.range.start - 1, timeZone: zone)
    }
  }

  var range: TimeRange { TimeRange(start: first.range.start, end: last.range.end) }

  var from: Date {
    get { Self.noon(first) }
    set {
      note(.from, isCorrected: newValue >= possibleFrom.upperBound)
      first = Self.earlier(day(newValue), last)
    }
  }

  var to: Date {
    get { Self.noon(last) }
    set {
      note(.to, isCorrected: newValue <= possibleTo.lowerBound || newValue >= possibleTo.upperBound)
      last = Self.later(Self.earlier(day(newValue), latest), first)
    }
  }

  // A field that limits what was typed gives exactly its bound, and any other day with its noon.
  var possibleFrom: PartialRangeThrough<Date> { ...Self.end(last) }
  var possibleTo: ClosedRange<Date> { Date(milliseconds: first.range.start)...Self.end(latest) }

  var hasUnseenCorrection: Bool { !unseen.isEmpty }

  mutating func correctionsWereSeen(upTo count: Int) {
    if count == corrections { unseen = [] }
  }

  private mutating func note(_ field: Field, isCorrected: Bool) {
    if isCorrected {
      corrections += 1
      unseen.insert(field)
    } else {
      unseen.remove(field)
    }
  }

  private func day(_ date: Date) -> ActivityDay { ActivityDay(containing: date.milliseconds, timeZone: zone) }

  private static func noon(_ day: ActivityDay) -> Date { Date(milliseconds: (day.range.start + day.range.end) / 2) }
  private static func end(_ day: ActivityDay) -> Date { Date(milliseconds: day.range.end - 1000) }
  private static func earlier(_ one: ActivityDay, _ other: ActivityDay) -> ActivityDay {
    one.range.start < other.range.start ? one : other
  }
  private static func later(_ one: ActivityDay, _ other: ActivityDay) -> ActivityDay {
    one.range.start > other.range.start ? one : other
  }
}
