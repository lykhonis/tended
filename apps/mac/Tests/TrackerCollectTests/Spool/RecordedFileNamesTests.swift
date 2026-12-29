import Foundation
import Testing
import TrackerCollect
import TrackerTestSupport

@Suite struct RecordedFileNamesTests {
  @Test(arguments: try Fixtures.recordedSpools())
  func everyFileThePluginRecordedHasAValidName(folder: URL) throws {
    let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
    try #require(!names.isEmpty)
    for name in names {
      #expect(SpoolFileName(name) != nil, "\(name)")
    }
  }
}
