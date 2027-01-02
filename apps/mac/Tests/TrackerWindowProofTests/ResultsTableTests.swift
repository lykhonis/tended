import Testing

@testable import TrackerWindowProof

@Suite struct ResultsTableTests {
  @Test func whatWasSeenStaysInItsCell() throws {
    let result = RowResult(row: .editor, outcome: .failed, seen: "a | b \\ c\nd")
    let bundle = SignedBundle(build: "b1", identifier: "dev.example.proof", certificate: nil)
    let line = try #require(
      ResultsTable(bundle: bundle, signature: .hardened, stillOpen: nil, results: [result]).text.split(separator: "\n")
        .last)
    #expect(line.hasPrefix("| 3 | "))
    #expect(line.hasSuffix(" | failed | a \\| b \\\\ c d |"))
  }
}
