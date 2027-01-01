import Testing
import TrackerCore

@testable import TrackerWindowProof

@Suite struct RowJudgementTests {
  private static func window(_ document: String?, _ kind: DocumentKind?) -> ShownWindow {
    ShownWindow(
      app: "dev.example.editor", appName: nil, title: "Tended proof", document: document, documentKind: kind,
      address: nil, webApp: nil)
  }

  @Test(
    arguments: [
      ("/sample/a.txt", .file, true), ("/sample/a.txt", .folder, false), ("/sample/a.txt", nil, false),
      ("/sample/b.txt", .file, false), (nil, nil, false),
    ] as [(String?, DocumentKind?, Bool)])
  func anEditorNamesItsFile(document: String?, kind: DocumentKind?, passes: Bool) {
    let expected = ExpectedDocument(path: "/sample/a.txt")
    #expect((expected.problem(in: Self.window(document, kind)) == nil) == passes)
  }

  @Test func theTwoNamesOfTheTemporaryFolderAreOne() {
    let expected = ExpectedDocument(path: "/private/tmp/sample.txt")
    #expect(expected.problem(in: Self.window("/tmp/sample.txt", .file)) == nil)
  }

  private static func part(_ outcome: RowOutcome) -> PartResult {
    PartResult(name: "Sample", outcome: outcome, seen: "Seen")
  }

  @Test(
    arguments: [
      ([.passed, .passed], .passed), ([.passed, .skipped], .passed), ([.passed, .failed], .failed),
      ([.skipped, .failed], .failed), ([.skipped, .skipped], .skipped), ([], .skipped),
    ] as [([RowOutcome], RowOutcome)])
  func aRowIsWhatItsPartsAre(parts: [RowOutcome], outcome: RowOutcome) {
    #expect(RowResult(row: .editor, parts: parts.map(Self.part)).outcome == outcome)
  }

  @Test func theRowThatTheOwnerLooksAtIsNeverPassed() {
    let outcomes: [RowOutcome] = [.passed, .failed, .skipped]
    for first in outcomes {
      for second in outcomes {
        let row = RowResult(row: .tabByAccessibility, parts: [first, second].map(Self.part))
        #expect(row.outcome == ([first, second].contains(.failed) ? .failed : .skipped))
      }
    }
  }
}

@Suite struct MinuteChangesTests {
  private func shown(_ title: String) -> WindowFront {
    .shown(
      ShownWindow(
        app: "dev.example.editor", appName: nil, title: title, document: nil, documentKind: nil, address: nil,
        webApp: nil))
  }

  @Test func theFullestMinuteIsGivenAndARepeatedRowIsNoChange() {
    let rows: [(at: Int64, front: WindowFront?)] = [
      (0, shown("1")), (10, shown("1")), (20, shown("2")), (59_999, nil), (60_000, shown("2")), (60_001, shown("3")),
      (60_002, shown("2")), (60_003, .withheld), (180_000, shown("1")),
    ]
    #expect(MinuteChanges.most(in: rows, from: 0) == 4)
    #expect(MinuteChanges.most(in: [], from: 0) == 0)
  }
}
