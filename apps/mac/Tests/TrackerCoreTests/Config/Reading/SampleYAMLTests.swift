import Testing
import TrackerCore

@Suite struct SampleYAMLTests {
  @Test func everyKeyAndValueHasItsPlace() throws {
    let tree = try SampleYAML.tree(
      """
      # a comment
      a: 1
      b:
        - x: "no"
          y:
        - z
      """)
    #expect(
      tree
        == .map(
          [
            ConfigTreeEntry(key: "a", keyMark: mark(2, 1), value: .scalar("1", quoted: false, mark(2, 4))),
            ConfigTreeEntry(
              key: "b", keyMark: mark(3, 1),
              value: .list(
                [
                  .map(
                    [
                      ConfigTreeEntry(key: "x", keyMark: mark(4, 5), value: .scalar("no", quoted: true, mark(4, 8))),
                      ConfigTreeEntry(key: "y", keyMark: mark(5, 5), value: .scalar("", quoted: false, mark(5, 7))),
                    ], mark(4, 5)),
                  .scalar("z", quoted: false, mark(6, 5)),
                ], mark(4, 3))),
          ], mark(2, 1)))
  }

  @Test(arguments: ["a: [1]", "a: &x 1", "a: \"x\\n\"", "a: 'x'", "a: 1\n   b: 2", "a: 1 # one"])
  func whatItDoesNotKnowFails(text: String) {
    #expect(throws: SampleYAML.NotUnderstood.self) { try SampleYAML.tree(text) }
  }

  private func mark(_ line: Int, _ column: Int) -> SourceMark {
    SourceMark(line: line, column: column)
  }
}
