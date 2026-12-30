import Foundation
import Testing
import TrackerTestSupport

@Suite struct FixturesTests {
  @Test func resolvesUnderTheFixturesPackageOfTheRepository() {
    #expect(FileManager.default.fileExists(atPath: Repository.root.appending(path: "nx.json").path))
    #expect(Fixtures.url("spool/sample.jsonl").path == Repository.root.path + "/packages/fixtures/spool/sample.jsonl")
  }
}
