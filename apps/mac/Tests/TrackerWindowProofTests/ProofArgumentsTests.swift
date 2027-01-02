import Testing

@testable import TrackerWindowProof

@Suite struct ProofArgumentsTests {
  private static let adHoc = [
    "--output", "/out", "--results", "/out/r.md", "--build", "b1", "--identifier", "dev.example.proof",
  ]
  private static let hash = String(repeating: "A", count: 40)
  private static let signed = adHoc + ["--signed-by", "Sample Signing", "--certificate", hash]

  @Test func withoutRowsAllAreChosen() throws {
    let arguments = try #require(ProofArguments(Self.signed))
    #expect(arguments.rows == Set(ProofRow.allCases))
    #expect(!arguments.isDry)
    #expect(arguments.minutes == 30)
    #expect(arguments.output == "/out")
    #expect(arguments.results == "/out/r.md")
    #expect(arguments.bundle.build == "b1")
    #expect(arguments.bundle.identifier == "dev.example.proof")
    #expect(arguments.bundle.certificate == Certificate(name: "Sample Signing", hash: Self.hash))
  }

  @Test func rowsAndDryAreRead() throws {
    let arguments = try #require(ProofArguments(Self.signed + ["--rows", "1,12", "--dry"]))
    #expect(arguments.rows == [.permissionSurvives, .libraryInjection])
    #expect(arguments.isDry)
  }

  @Test func theMinutesAreRead() throws {
    #expect(try #require(ProofArguments(Self.signed + ["--minutes", "5"])).minutes == 5)
  }

  @Test func withoutACertificateTheBundleIsSignedAdHoc() throws {
    #expect(try #require(ProofArguments(Self.adHoc)).bundle.certificate == nil)
  }

  @Test(arguments: ["adhoc", "-"])
  func noNameMeansAdHoc(name: String) throws {
    let arguments = try #require(ProofArguments(Self.adHoc + ["--signed-by", name, "--certificate", Self.hash]))
    #expect(arguments.bundle.certificate?.name == name)
  }

  @Test(arguments: [
    ["--rows"], ["--rows", ""], ["--rows", "0"], ["--rows", "13"], ["--rows", "1,"], ["--rows", "one"],
    ["--dry", "--dry"], ["--build", "b2"], ["--results", "/other.md"], ["extra"], ["--minutes", "0"],
    ["--minutes", "121"], ["--minutes", "one"], ["--minutes"], ["--probe"],
    ["--signed-by", "Sample Signing"], ["--certificate", hash],
  ])
  func whatIsNotKnownIsRefused(more: [String]) {
    #expect(ProofArguments(Self.adHoc + more) == nil)
  }

  @Test(arguments: ["--output", "--results", "--build", "--identifier"])
  func whatIsMissingIsRefused(option: String) throws {
    let index = try #require(Self.adHoc.firstIndex(of: option))
    var arguments = Self.adHoc
    arguments.removeSubrange(index...(index + 1))
    #expect(ProofArguments(arguments) == nil)
  }
}
