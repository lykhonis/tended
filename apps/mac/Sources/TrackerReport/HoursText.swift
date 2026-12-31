import Foundation

public enum HoursText {
  /// Two decimals, halves up.
  public static func words(_ hours: Decimal, locale: Locale) -> String {
    hours.formatted(
      Decimal.FormatStyle(locale: locale).precision(.fractionLength(2))
        .rounded(rule: .toNearestOrAwayFromZero))
  }
}
