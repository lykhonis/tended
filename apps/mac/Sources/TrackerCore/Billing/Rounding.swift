import Foundation

/// The client's rounding of a time. A time stays in whole milliseconds, before and after; hours and amounts are made
/// from the rounded one, each in one step.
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

  /// An hour figure that has no end, such as that of 5 minutes, has 10 decimals, so that adding figures stays exact.
  static func hours(_ milliseconds: Int64) -> Decimal {
    (Decimal(milliseconds) / Decimal(hour)).rounded(toDecimals: 10)
  }

  /// nil for a currency without a known smallest unit, which the configuration refuses.
  static func amount(_ milliseconds: Int64, at rate: Rate) -> Money? {
    Money.fractionDigits(currency: rate.currency).map { decimals in
      // Multiplied first: the hours themselves can have no end.
      let exact = Decimal(milliseconds) * rate.perHour / Decimal(hour)
      return Money(amount: exact.rounded(toDecimals: decimals), currency: rate.currency)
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
