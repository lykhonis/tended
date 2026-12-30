import Foundation
import Testing

/// A title stays on the owner's screen: nothing of the history import writes to a log or to the output of a command.
@Suite struct HistoryLogRuleTests {
  @Test func noSourceOfTheHistoryImportLogsOrPrints() throws {
    let forbidden = #/\bLogger\b|\bprint\(|\bNSLog\b/#
    let folder = (0..<4).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
      .appending(path: "Sources/TrackerCollect/History")
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
    try #require(!files.isEmpty, "no source file under \(folder.path)")
    for file in files {
      let source = try String(contentsOf: folder.appending(path: file), encoding: .utf8)
      #expect(source.firstMatch(of: forbidden) == nil, "\(file) writes to a log or prints")
    }
  }
}
