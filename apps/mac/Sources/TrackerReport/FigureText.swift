import Foundation
import TrackerCore

/// The figures of a report as text. All formats are Foundation's for `Decimal`, which keep every digit.
struct FigureText {
  let locale: Locale

  /// Two decimals, halves up.
  func hours(_ hours: Decimal) -> String {
    hours.formatted(
      Decimal.FormatStyle(locale: locale).precision(.fractionLength(2))
        .rounded(rule: .toNearestOrAwayFromZero))
  }

  /// Without the currency.
  func price(_ figure: Decimal, currency: String) -> String {
    figure.formatted(Decimal.FormatStyle(locale: locale).precision(Self.precision(currency)))
  }

  func money(_ figure: Decimal, currency: String) -> String {
    // The code and not the symbol, because several currencies share one. Foundation's format for money is not used,
    // because some locales have other separators in it than in their numbers.
    "\(currency)\u{A0}\(price(figure, currency: currency))"
  }

  func duration(seconds: Int) -> String {
    Duration.seconds(seconds).formatted(.time(pattern: .hourMinuteSecond).locale(locale))
  }

  /// A day that is none is shown as it is.
  func day(_ day: LocalDay) -> String {
    let style = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
    // 30 February is read as a day in March.
    guard let date = try? Date(day, strategy: style), date.formatted(style) == day else {
      return MarkdownText.text(day)
    }
    return date.formatted(
      Date.FormatStyle(
        date: .abbreviated, time: .omitted, locale: locale, calendar: Calendar(identifier: .gregorian), timeZone: .gmt))
  }

  /// At least the decimals of the currency, and every further one that the figure has.
  private static func precision(_ currency: String) -> NumberFormatStyleConfiguration.Precision {
    .fractionLength((Money.fractionDigits(currency: currency) ?? 0)...)
  }
}
