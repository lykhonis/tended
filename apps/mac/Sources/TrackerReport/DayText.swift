import Foundation

public enum DayText {
  public static func words(_ moment: Date, locale: Locale, timeZone: TimeZone) -> String {
    moment.formatted(
      Date.FormatStyle(
        date: .abbreviated, time: .omitted, locale: locale, calendar: Calendar(identifier: .gregorian),
        timeZone: timeZone))
  }
}
