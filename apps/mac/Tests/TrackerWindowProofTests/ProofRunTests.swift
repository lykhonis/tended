import Foundation
import Testing
import TrackerTestSupport

@testable import TrackerWindowProof

@Suite struct ProofRunTests {
  private static let certificate = Certificate(name: "Sample Signing", hash: "AA11")
  private static let first = SignedBundle(build: "b1", identifier: "dev.example.proof", certificate: certificate)
  private static let second = SignedBundle(build: "b2", identifier: "dev.example.proof", certificate: certificate)

  private let folder: TemporaryFolder

  init() throws {
    folder = try TemporaryFolder(prefix: "window-proof")
  }

  private func run(
    _ bundle: SignedBundle = first, rows: Set<ProofRow> = [.permissionSurvives], isDry: Bool = false,
    in system: FakeSystem
  ) async throws {
    let arguments = ProofArguments(
      rows: rows, isDry: isDry, minutes: 1, output: folder.path, results: "\(folder.path)/results.md", bundle: bundle)
    try await ProofRun(arguments: arguments, system: system.system).run()
  }

  private func rows() throws -> [[String]] {
    try folder.text("results.md").split(separator: "\n").filter { $0.hasPrefix("|") }.dropFirst(2)
      .map { $0.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) } }
  }

  private func firstRow() throws -> (result: String, seen: String) {
    let row = try #require(rows().first)
    return (row[2], row[3])
  }

  @Test(arguments: [first, SignedBundle(build: "b1", identifier: "dev.example.proof", certificate: nil)])
  func aDryRunListsTwelveSkippedRowsAndAsksNothing(bundle: SignedBundle) async throws {
    let system = FakeSystem(allowedAfter: 0)
    try await run(bundle, isDry: true, in: system)
    #expect(try rows().map { $0[0] } == (1...12).map(String.init))
    #expect(try rows().allSatisfy { $0[2] == "skipped" })
    #expect(system.prompts.isEmpty)
    #expect(system.pauses == 0)
    #expect(system.probes.isEmpty)
    #expect(try folder.entries() == ["results.md"])
  }

  @Test(
    arguments: [
      (.hardened, "Hardened runtime: yes"), (.notHardened, "Hardened runtime: no"),
      (.unreadable(-67062), "Hardened runtime: no"),
    ] as [(CodeSignature, String)])
  func theHardenedRuntimeStandsAboveTheTable(signature: CodeSignature, line: String) async throws {
    try await run(isDry: true, in: FakeSystem(allowedAfter: nil, signature: signature))
    let lines = try folder.text("results.md").components(separatedBy: "\n")
    #expect(try #require(lines.firstIndex(of: line)) < #require(lines.firstIndex { $0.hasPrefix("|") }))
  }

  @Test(arguments: [CodeSignature.hardened, .notHardened])
  func aTrustFileThatDoesNotSayHowItWasSignedStartsAnew(signature: CodeSignature) async throws {
    try folder.write(#"{"build":"b0","identifier":"dev.example.proof","certificateHash":"AA11"}"#, to: "trust.json")
    try await run(in: FakeSystem(allowedAfter: 0, signature: signature))
    #expect(try firstRow().result == "skipped")
    #expect(try firstRow().seen.contains("Started anew, because the hardened runtime changed"))
    try await run(Self.second, in: FakeSystem(allowedAfter: 0, signature: signature))
    #expect(try firstRow().result == "passed")
  }

  @Test(arguments: [(CodeSignature.hardened, CodeSignature.notHardened), (.notHardened, .hardened)])
  func anotherHardenedRuntimeStartsAnew(before: CodeSignature, after: CodeSignature) async throws {
    try await run(in: FakeSystem(allowedAfter: 0, signature: before))
    try await run(Self.second, in: FakeSystem(allowedAfter: 0, signature: after))
    #expect(try firstRow().result == "skipped")
    #expect(try firstRow().seen.contains("the hardened runtime changed"))
  }

  @Test func theBuildTheSignatureAndTheNumberOfRowsStandAboveTheTable() async throws {
    try await run(isDry: true, in: FakeSystem(allowedAfter: nil))
    let lines = try folder.text("results.md").split(separator: "\n")
    #expect(lines.contains("Build: b1"))
    #expect(lines.contains("Signed: Sample Signing"))
    #expect(lines.contains("Rows: 12"))
  }

  @Test func aRowThatIsNotChosenIsNotRun() async throws {
    let system = FakeSystem(allowedAfter: 0)
    try await run(rows: [.webApp, .monitor], in: system)
    #expect(system.prompts.isEmpty)
    #expect(try firstRow() == ("skipped", "Not chosen"))
    #expect(try rows().allSatisfy { $0[2] == "skipped" })
  }

  @Test func theFirstRunAsksAndTheNextBuildPassesWithoutBeingAsked() async throws {
    let asked = FakeSystem(allowedAfter: 3)
    try await run(in: asked)
    #expect(try firstRow().result == "skipped")
    #expect(try firstRow().seen.contains("Run again"))
    #expect(asked.prompts.filter { $0 }.count == 1)
    #expect(asked.pauses == 3)
    #expect(try folder.entries() == ["results.md", "trust.json"])

    try await run(in: FakeSystem(allowedAfter: 0))
    #expect(try firstRow().result == "skipped")
    #expect(try firstRow().seen.contains("Run again"))

    let rebuilt = FakeSystem(allowedAfter: 0)
    let remembered = try folder.text("trust.json")
    try await run(Self.second, in: rebuilt)
    #expect(try firstRow().result == "passed")
    #expect(rebuilt.prompts == [false])
    #expect(try folder.text("trust.json") == remembered)
    #expect(try rows().dropFirst().allSatisfy { $0[2] == "skipped" })
  }

  @Test func aRunThatIsNotAllowedInFiveMinutesRemembersNothing() async throws {
    let system = FakeSystem(allowedAfter: nil)
    try await run(in: system)
    #expect(system.pauses == 300)
    #expect(try firstRow().result == "skipped")
    #expect(try firstRow().seen.contains("Run again"))
    #expect(try folder.entries() == ["results.md"])
  }

  @Test func aRunThatIsTrustedWithoutTheFileRemembersIt() async throws {
    let system = FakeSystem(allowedAfter: 0)
    try await run(in: system)
    #expect(system.prompts == [false])
    #expect(try firstRow().result == "skipped")
    #expect(try firstRow().seen.contains("Run again"))
    #expect(try folder.entries() == ["results.md", "trust.json"])
  }

  @Test func aPermissionThatIsGoneFailsWithoutAsking() async throws {
    try await run(in: FakeSystem(allowedAfter: 0))
    let system = FakeSystem(allowedAfter: nil)
    try await run(Self.second, in: system)
    #expect(try firstRow().result == "failed")
    #expect(system.prompts == [false])
    #expect(system.pauses == 0)
  }

  @Test(
    arguments: [
      (SignedBundle(build: "b2", identifier: "dev.example.other", certificate: certificate), "identifier"),
      (
        SignedBundle(
          build: "b2", identifier: "dev.example.proof", certificate: Certificate(name: "Sample Signing", hash: "BB22")),
        "certificate"
      ),
    ], [0, 2, nil] as [Int?])
  func anotherIdentifierOrCertificateStartsAnew(
    given: (other: SignedBundle, changed: String), allowedAfter: Int?
  ) async throws {
    let (other, changed) = given
    try await run(in: FakeSystem(allowedAfter: 0))
    let system = FakeSystem(allowedAfter: allowedAfter)
    try await run(other, in: system)
    #expect(try firstRow().result == "skipped")
    #expect(try firstRow().seen.contains("Started anew, because the \(changed) changed"))
    #expect(try firstRow().seen.contains("Run again"))
    #expect(system.prompts.contains(true) == (allowedAfter != 0))

    let next = SignedBundle(build: "b3", identifier: other.identifier, certificate: other.certificate)
    try await run(next, in: FakeSystem(allowedAfter: 0))
    #expect(try firstRow().result == (allowedAfter == nil ? "skipped" : "passed"))
  }

  @Test func aCertificateWithAnotherNameIsTheSame() async throws {
    try await run(in: FakeSystem(allowedAfter: 0))
    let renamed = Certificate(name: "Other Signing", hash: "AA11")
    try await run(
      SignedBundle(build: "b2", identifier: "dev.example.proof", certificate: renamed), in: FakeSystem(allowedAfter: 0))
    #expect(try firstRow().result == "passed")
  }

  @Test func aTrustFileThatCannotBeReadFailsAndStays() async throws {
    try folder.write("no JSON", to: "trust.json")
    try await run(in: FakeSystem(allowedAfter: 0))
    #expect(
      try firstRow() == (
        "failed", "The row stopped (trust.json, beside the results, is damaged. Delete it and run again)"
      ))
    #expect(try folder.text("trust.json") == "no JSON")
  }

  @Test(arguments: [(nil, "not trusted"), (0, "was trusted")] as [(Int?, String)])
  func anAdHocRunIsAComparisonOnly(allowedAfter: Int?, words: String) async throws {
    try folder.write("signed trust", to: "trust.json")
    let system = FakeSystem(allowedAfter: allowedAfter)
    try await run(SignedBundle(build: "b1", identifier: "dev.example.proof", certificate: nil), in: system)
    #expect(system.prompts == [false])
    #expect(system.pauses == 0)
    #expect(try firstRow().result == "skipped")
    #expect(try firstRow().seen.contains(words))
    #expect(try folder.text("results.md").contains("Signed: ad hoc"))
    #expect(try folder.text("trust.json") == "signed trust")
    #expect(try folder.entries() == ["results.md", "trust.json"])
  }
}
