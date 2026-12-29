import Foundation

extension Money {
  /// The decimals of the currency's smallest unit, from Foundation's currency data; nil for a code it does not know.
  public static func fractionDigits(currency: String) -> Int? {
    fractionDigitsByCurrency[currency]
  }

  // NumberFormatter gives an unknown code 2 decimals, so only the codes Foundation lists are asked for.
  private static let fractionDigitsByCurrency: [String: Int] = {
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.numberStyle = .currency
    return Locale.Currency.isoCurrencies.reduce(into: [:]) { digits, currency in
      formatter.currencyCode = currency.identifier
      digits[currency.identifier] = formatter.maximumFractionDigits
    }
  }()
}
