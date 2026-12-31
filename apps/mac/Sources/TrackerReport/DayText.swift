import Foundation
import TrackerCore

public enum DayText {
  public static func words(_ moment: Date, locale: Locale, timeZone: TimeZone) -> String {
    moment.formatted(
      Date.FormatStyle(
        date: .abbreviated, time: .omitted, locale: locale, calendar: Calendar(identifier: .gregorian),
        timeZone: timeZone))
  }

  public static func words(_ day: LocalDay, locale: Locale) -> String? {
    DayInGMT.start(of: day).map { words(Date(milliseconds: $0), locale: locale, timeZone: .gmt) }
  }
}
