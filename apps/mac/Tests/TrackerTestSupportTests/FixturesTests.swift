import Foundation
import Testing
import TrackerTestSupport

@Suite struct FixturesTests {
  @Test func resolvesUnderTheFixturesPackageOfTheRepository() {
    let root = (0..<5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    #expect(FileManager.default.fileExists(atPath: root.appending(path: "nx.json").path))
    #expect(Fixtures.url("spool/sample.jsonl").path == root.path + "/packages/fixtures/spool/sample.jsonl")
  }
}
