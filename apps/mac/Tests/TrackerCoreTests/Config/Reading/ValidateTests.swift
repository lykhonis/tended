import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct ValidateTests {
  @Test(arguments: 0..<300 as Range<UInt64>)
  func aValidDocumentHasNoIssue(seed: UInt64) {
    var random = RandomConfigs(generator: SeededGenerator(seed: seed))
    let document = random.document()
    #expect(Config.validate(document, current: document) == [])
  }

  @Test func aRateThatIsNoAmountIsAnIssue() throws {
    let tooFine = try #require(Decimal(string: "100.12345"))
    for perHour in [Decimal.nan, -1, tooFine, Decimal(sign: .plus, exponent: 100, significand: 1)] {
      #expect(
        found(document([client("a", terms(amount(perHour)))])) == [Found(.invalidAmount, "/clients/a/rate")])
      #expect(
        found(document([client("a", terms(amount(1), agentRate: amount(perHour)))]))
          == [Found(.invalidAmount, "/clients/a/agentRate")])
    }
  }

  @Test(arguments: ["", "/", "work", "/work/", "/work/../a"])
  func aFolderThatIsNoPathIsAnIssue(path: String) {
    let folder = ConfigFolder(path: path, projectID: nil)
    #expect(found(document([client("a", folders: [folder])])) == [Found(.invalidPath, "/clients/a/folders/0/path")])
    #expect(found(document(ignoredFolders: [path])) == [Found(.invalidPath, "/ignoredFolders/0")])
    #expect(found(document(sharedFolders: [path])) == [Found(.invalidPath, "/sharedFolders/0/path")])
  }

  @Test func theRatesOfAClientHaveOneCurrency() {
    #expect(
      found(document([client("a", terms(amount(100, "EUR"), agentRate: amount(50, "USD")))]))
        == [Found(.invalidCurrency, "/clients/a/currency")])
  }

  @Test(arguments: [("HKD", "H\u{212A}D"), ("H\u{212A}D", "HKD"), ("EUR", "ABC"), ("EUR", "")])
  func theCurrencyOfTheAgentRateIsChecked(currency: String, agentCurrency: String) {
    let codes = found(document([client("a", terms(amount(100, currency), agentRate: amount(50, agentCurrency)))]))
    #expect(!codes.isEmpty && codes.allSatisfy { $0 == Found(.invalidCurrency, "/clients/a/currency") })
  }

  @Test func anAgentRateNeedsARate() {
    #expect(
      found(document([client("a", terms(agentRate: amount(50)))])) == [Found(.missingKey, "/clients/a/rate")])
  }

  @Test func theOtherRulesHoldForADocumentToo() {
    #expect(
      found(document(settings: .defaults.with(idleAfterSeconds: 119))) == [
        Found(.outOfRange, "/settings/idleAfterSeconds")
      ])
    #expect(
      found(document([client("a", terms(roundingStepMinutes: 61))])) == [
        Found(.outOfRange, "/clients/a/roundingStepMinutes")
      ])
    #expect(found(document([client("a", terms(amount(1, "ABC")))])) == [Found(.invalidCurrency, "/clients/a/currency")])
    #expect(found(document([client("A")])) == [Found(.invalidID, "/clients/0/id")])
    #expect(found(document([client("a", name: "")])) == [Found(.outOfRange, "/clients/a/name")])
    #expect(
      found(document([client("a", name: "A"), client("a", name: "B")])) == [Found(.duplicateID, "/clients/a/id")])
    #expect(
      found(document([client("a", name: "A"), client("b", name: "A")])) == [Found(.duplicateName, "/clients/b/name")])
    #expect(found(document(ignoredFolders: ["/a", "/a"])) == [Found(.duplicatePath, "/ignoredFolders/~1a")])
    #expect(found(document(sharedFolders: ["/a", "/a"])) == [Found(.duplicatePath, "/sharedFolders/~1a/path")])
    let folder = ConfigFolder(path: "/a", projectID: "p")
    #expect(
      found(document([client("a", folders: [folder])])) == [Found(.unknownProject, "/clients/a/folders/~1a/project")])
  }

  private struct Found: Equatable {
    let code: ConfigIssueCode
    let path: String

    init(_ code: ConfigIssueCode, _ path: String) {
      self.code = code
      self.path = path
    }
  }

  private func found(_ document: ConfigDocument) -> [Found] {
    Config.validate(document, current: Config.empty).map { Found($0.code, $0.path) }
  }
}
