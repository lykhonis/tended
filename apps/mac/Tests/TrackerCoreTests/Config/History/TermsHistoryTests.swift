import Foundation
import Testing
import TrackerCore

@Suite struct TermsHistoryTests {
  private func history(_ versions: [(BillingTerms, LocalDay)]) -> ConfigHistory {
    ConfigHistory(
      versions: versions.enumerated().map { index, item in
        version(index + 1, document([client("client-a", item.0)]), from: item.1)
      })
  }

  private func value(_ history: ConfigHistory, on day: LocalDay) -> ResolvedTerms {
    history.terms.value(clientID: "client-a", on: day, settings: history.settings.value(on: day))
  }

  @Test func aClientWithoutTermsHasTheDefaultsAndTheGlobalValues() {
    let settings = GlobalSettings(
      idleAfterSeconds: 200, attendedWaitLimitSeconds: 500, readingSecondsPer1000Tokens: 100,
      readingLimitSeconds: 400, agentRunLimitSeconds: 3600, roundingStepMinutes: 10, roundingMode: .nearest)
    let expected = ResolvedTerms(
      rate: nil, agentBilled: true, agentRate: nil, agentGrouping: .separate, attendedWaitBilled: true,
      attendedWaitLimitSeconds: 500, roundingStepMinutes: 10, roundingMode: .nearest)
    let history = history([(.defaults, "2026-01-01")])
    #expect(history.terms.value(clientID: "client-a", on: "2026-01-01", settings: settings) == expected)
    #expect(history.terms.value(clientID: "unknown", on: "2026-01-01", settings: settings) == expected)
  }

  @Test func theClientsOwnValuesComeFirst() {
    let own = terms(
      amount(100), agentRate: amount(50), agentBilled: false, agentGrouping: .merged, attendedWaitBilled: false,
      attendedWaitLimitSeconds: 0, roundingStepMinutes: 6, roundingMode: RoundingMode.none)
    #expect(
      value(history([(own, "2026-01-01")]), on: "2026-01-01")
        == ResolvedTerms(
          rate: amount(100), agentBilled: false, agentRate: amount(50), agentGrouping: .merged,
          attendedWaitBilled: false, attendedWaitLimitSeconds: 0, roundingStepMinutes: 6, roundingMode: .none))
  }

  @Test func theAgentRateIsTheRateWhenThereIsNone() {
    let history = history([(terms(amount(100)), "2026-01-01"), (terms(amount(110)), "2026-01-10")])
    #expect(value(history, on: "2026-01-09").agentRate == amount(100))
    #expect(value(history, on: "2026-01-10").agentRate == amount(110))
  }

  @Test func aGlobalValueReturnsWhenTheClientsOwnIsTakenAway() {
    let history = history([
      (terms(roundingStepMinutes: 6), "2026-01-01"), (terms(), "2026-01-10"),
    ])
    #expect(value(history, on: "2026-01-09").roundingStepMinutes == 6)
    #expect(value(history, on: "2026-01-10").roundingStepMinutes == 15)
  }

  @Test func aRateTakenAwayIsGoneFromThatDay() {
    let history = history([(terms(amount(100)), "2026-01-01"), (terms(), "2026-01-10")])
    #expect(value(history, on: "2026-01-09").rate == amount(100))
    #expect(value(history, on: "2026-01-10").rate == nil)
    #expect(value(history, on: "2026-01-10").agentRate == nil)
  }

  @Test func theOtherTermsEachCarryTheirOwnDay() {
    let history = history([
      (terms(agentGrouping: .merged), "2026-01-01"),
      (terms(agentBilled: false, agentGrouping: .merged), "2026-01-10"),
      (terms(agentBilled: false, agentGrouping: .merged, attendedWaitBilled: false), "2026-01-05"),
    ])
    let fifth = value(history, on: "2026-01-05")
    #expect(!fifth.attendedWaitBilled)
    #expect(fifth.agentBilled)
    #expect(!value(history, on: "2026-01-10").agentBilled)
  }

  private let euro = terms(amount(100), agentRate: amount(50))
  private let dollar = terms(amount(110, "USD"), agentRate: amount(55, "USD"))
  private let dollarAgent = terms(amount(110, "USD"), agentRate: amount(60, "USD"))

  @Test func thePriceOfADayComesFromOneVersion() {
    let history = history([(euro, "2026-01-01"), (dollar, "2026-01-10"), (dollarAgent, "2026-01-05")])
    #expect(value(history, on: "2026-01-04").rate == amount(100))
    #expect(value(history, on: "2026-01-04").agentRate == amount(50))
    for day in ["2026-01-05", "2026-01-09", "2026-01-10"] {
      #expect(value(history, on: day).rate == amount(110, "USD"))
      #expect(value(history, on: day).agentRate == amount(60, "USD"))
    }
    for day in (1...20).map(RandomConfigs<SystemRandomNumberGenerator>.day) {
      #expect(value(history, on: day).rate?.currency == value(history, on: day).agentRate?.currency)
    }
  }

  @Test func withoutTheEarlierDayTheOldPriceStaysUntilTheChange() {
    let history = history([(euro, "2026-01-01"), (dollar, "2026-01-10"), (dollarAgent, "2026-01-12")])
    #expect(value(history, on: "2026-01-09").rate == amount(100))
    #expect(value(history, on: "2026-01-09").agentRate == amount(50))
    #expect(value(history, on: "2026-01-11").agentRate == amount(55, "USD"))
    #expect(value(history, on: "2026-01-12").agentRate == amount(60, "USD"))
  }

  @Test func aVersionThatChangesOnlyAnotherTermLeavesThePriceAlone() {
    let unbilled = terms(amount(110, "USD"), agentRate: amount(55, "USD"), agentBilled: false)
    let history = history([(euro, "2026-01-01"), (dollar, "2026-01-10"), (unbilled, "2026-01-05")])
    let fifth = value(history, on: "2026-01-05")
    #expect(!fifth.agentBilled)
    #expect(fifth.rate == amount(100))
    #expect(fifth.agentRate == amount(50))
  }

  @Test func aRateWrittenWithZerosIsNoChange() {
    let zeros = terms(amount(Decimal(string: "110.00") ?? 0, "USD"), agentRate: amount(55, "USD"))
    let history = history([(euro, "2026-01-01"), (dollar, "2026-01-10"), (zeros, "2026-01-05")])
    #expect(value(history, on: "2026-01-05").rate == amount(100))
  }
}
