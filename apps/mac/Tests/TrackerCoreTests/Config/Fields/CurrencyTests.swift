import Testing
import TrackerCore

@Suite struct CurrencyTests {
  @Test(arguments: [("EUR", 2), ("USD", 2), ("GBP", 2), ("JPY", 0), ("KRW", 0), ("KWD", 3)])
  func aKnownCurrencyHasItsFractionDigits(currency: String, digits: Int) {
    #expect(Money.fractionDigits(currency: currency) == digits)
  }

  @Test(arguments: ["ABC", "ZZZ", "eur", "Eur", "EU", "EURO", " EUR", ""])
  func anUnknownCodeHasNone(currency: String) {
    #expect(Money.fractionDigits(currency: currency) == nil)
  }
}
