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
    ZoneHistory(changes: []).range(of: day).first.map {
      words(Date(milliseconds: $0.start), locale: locale, timeZone: .gmt)
    }
  }
}
