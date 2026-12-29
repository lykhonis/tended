import Testing
import TrackerCollect

@Suite struct SpoolFileNameTests {
  @Test func aServerNameGivesItsParts() throws {
    let name = try #require(SpoolFileName("server-101-0a1b2c3d4e5f.1768467600000.jsonl"))
    #expect(name.text == "server-101-0a1b2c3d4e5f.1768467600000.jsonl")
    #expect(name.writer == "server-101-0a1b2c3d4e5f")
    #expect(name.part == .server)
    #expect(name.processID == 101)
    #expect(name.startedAt == 1_768_467_600_000)
  }

  @Test func aTerminalNameGivesItsParts() throws {
    let name = try #require(SpoolFileName("tui-7-5f4e3d2c1b0a.1.jsonl"))
    #expect(name.writer == "tui-7-5f4e3d2c1b0a")
    #expect(name.part == .terminal)
    #expect(name.processID == 7)
    #expect(name.startedAt == 1)
  }

  @Test(arguments: [
    "", "notes.jsonl", "server-101-0a1b2c3d4e5f.1.json", "server-101-0a1b2c3d4e5f.1.jsonl.bak",
    ".server-101-0a1b2c3d4e5f.1.jsonl", "server-101-0a1b2c3d4e5f.1.jsonl\n", "server-101-0a1b2c3d4e5f.jsonl",
    "other-101-0a1b2c3d4e5f.1.jsonl", "server-101-0a1b2c3d4e5.1.jsonl", "server-101-0a1b2c3d4e5f0.1.jsonl",
    "server-101-0A1B2C3D4E5F.1.jsonl", "server-101-0a1b2c3d4e5g.1.jsonl", "server--0a1b2c3d4e5f.1.jsonl",
    "server-0-0a1b2c3d4e5f.1.jsonl", "server--1-0a1b2c3d4e5f.1.jsonl", "server-0101-0a1b2c3d4e5f.1.jsonl",
    "server-2147483648-0a1b2c3d4e5f.1.jsonl", "server-101-0a1b2c3d4e5f.9223372036854775808.jsonl",
    "server-101-0a1b2c3d4e5f.-1.jsonl", "server-101-0a1b2c3d4e5f.1.5.jsonl", "server-١٠١-0a1b2c3d4e5f.1.jsonl",
    "../server-101-0a1b2c3d4e5f.1.jsonl",
  ])
  func anyOtherNameIsRefused(text: String) {
    #expect(SpoolFileName(text) == nil)
  }
}
