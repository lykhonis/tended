import Foundation
import TrackerCore
import TrackerReport

/// Times in the words and on the clock of the viewer. They are given in milliseconds since 1970 in UTC.
struct LocalTime: Sendable {
  var locale = Locale.autoupdatingCurrent
  var timeZone = TimeZone.autoupdatingCurrent

  /// With the day, which for today and yesterday is their name.
  func dayAndTime(_ milliseconds: Int64) -> String { text(milliseconds, .medium) }
  func time(_ milliseconds: Int64) -> String { text(milliseconds, .none) }

  func day(_ milliseconds: Int64) -> String {
    DayText.words(
      Date(milliseconds: milliseconds), locale: locale, timeZone: timeZone)
  }

  func day(_ day: LocalDay) -> String { DayText.words(day, locale: locale) ?? day }

  func duration(_ milliseconds: Int64) -> String {
    milliseconds < ClockMinute.milliseconds ? length(milliseconds, in: [.seconds]) : hoursAndMinutes(milliseconds)
  }

  func hoursAndMinutes(_ milliseconds: Int64) -> String { length(milliseconds, in: [.hours, .minutes]) }

  func counter(_ seconds: Int) -> String {
    let style = Duration.TimeFormatStyle(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond)
    return Duration.seconds(seconds).formatted(style.locale(locale))
  }

  /// A full hour of the clock, as short as it goes.
  func hour(_ hour: Int) -> String {
    switch locale.hourCycle {
    case .zeroToTwentyThree, .oneToTwentyFour: return hour.formatted(.number.locale(locale))
    case .oneToTwelve, .zeroToEleven: break
    @unknown default: break
    }
    var style = Date.FormatStyle(locale: locale).hour()
    style.timeZone = .gmt
    return Date(timeIntervalSince1970: Double(hour) * 3600).formatted(style)
  }

  private func length(_ milliseconds: Int64, in units: Set<Duration.UnitsFormatStyle.Unit>) -> String {
    let style = Duration.UnitsFormatStyle(
      allowedUnits: units, width: .narrow, fractionalPart: .hide(rounded: .down))
    return Duration.milliseconds(milliseconds).formatted(style.locale(locale))
  }

  private func text(_ milliseconds: Int64, _ dateStyle: DateFormatter.Style) -> String {
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.timeZone = timeZone
    formatter.dateStyle = dateStyle
    formatter.timeStyle = .short
    formatter.formattingContext = .middleOfSentence
    formatter.doesRelativeDateFormatting = dateStyle != .none
    return formatter.string(from: Date(milliseconds: milliseconds))
  }
}
