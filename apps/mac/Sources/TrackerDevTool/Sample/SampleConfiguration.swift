import Foundation
import TrackerCore

/// The invented configuration of the fixture files: its text, and the values the app reads from that text.
struct SampleConfiguration {
  let source: String
  let document: ConfigDocument

  /// From the repository this tool was built in, because the text is YAML and the tool reads none.
  static func read() throws -> SampleConfiguration {
    let repository = (0..<6).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    let folder = repository.appending(path: "packages/fixtures/sample")
    return SampleConfiguration(
      source: try String(contentsOf: folder.appending(path: "config.yaml"), encoding: .utf8),
      document: try Config.decode(Data(contentsOf: folder.appending(path: "config.json"))))
  }
}
