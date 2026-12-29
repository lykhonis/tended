import Testing

@testable import TrackerDevTool

@Test func commandsAreNamed() {
  #expect(DevTool.commands == ["evaluate-history", "sample-data"])
}
