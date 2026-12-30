import Foundation

/// The client's rounding of a time in whole milliseconds, and what is made of it: hours of the rounded time, and an
/// amount of the hours that a report shows.
struct Rounding {
  private static let hour: Int64 = 3_600_000
  private static let minute: Int64 = 60_000

  let mode: RoundingMode
  let stepMinutes: Int

  func rounded(_ milliseconds: Int64) -> Int64 {
    switch mode {
    case .up: Self.multiple(of: step, notBelow: milliseconds)
    case .nearest: Self.multiple(of: step, nearestTo: milliseconds)
    // Two decimals of an hour.
    case .none: Self.multiple(of: Self.hour / 100, nearestTo: milliseconds)
    }
  }

  /// Two decimals. Those of a step that is no multiple of 3 minutes, such as 5, are not exact.
  static func hours(_ milliseconds: Int64) -> Decimal {
    (Decimal(milliseconds) / Decimal(hour)).rounded(toDecimals: 2)
  }

  /// nil for a currency without a known smallest unit, which the configuration refuses.
  static func amount(_ hours: Decimal, at rate: Rate) -> Money? {
    Money.fractionDigits(currency: rate.currency).map { decimals in
      Money(amount: (hours * rate.perHour).rounded(toDecimals: decimals), currency: rate.currency)
    }
  }

  private var step: Int64 { Int64(stepMinutes) * Self.minute }

  private static func multiple(of step: Int64, notBelow time: Int64) -> Int64 {
    (time + step - 1) / step * step
  }

  /// A half goes up.
  private static func multiple(of step: Int64, nearestTo time: Int64) -> Int64 {
    (time + step / 2) / step * step
  }
}

extension Decimal {
  /// Halves go up. No time, rate or amount is below zero.
  func rounded(toDecimals decimals: Int) -> Decimal {
    var exact = self
    var rounded = Decimal()
    NSDecimalRound(&rounded, &exact, decimals, .plain)
    return rounded
  }
}
