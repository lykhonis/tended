import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct RecordedLinesTests {
  @Test(arguments: try Fixtures.recordedSpools())
  func everyLineThePluginRecordedParses(folder: URL) throws {
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    try #require(!files.isEmpty)
    for file in files {
      let lines = try SpoolLines.all(in: file)
      #expect(!lines.isEmpty, "\(file.lastPathComponent)")
      for (index, line) in lines.enumerated() {
        if case .skipped(let reason) = ObservationLine.parse(line) {
          Issue.record("\(file.lastPathComponent):\(index + 1) is skipped as \(reason)")
        }
      }
    }
  }
}
