import Foundation
import TrackerTestSupport

/// The tool as a process of its own, for what a call inside the tests cannot show.
enum BuiltTool {
  static func process(_ arguments: [String], environment: [String: String]) -> Process {
    let products = Bundle(for: TemporaryFolder.self).bundleURL.deletingLastPathComponent()
    let process = Process()
    process.executableURL = products.appending(path: "TrackerDevTool")
    process.arguments = arguments
    process.environment = environment
    process.standardError = FileHandle.nullDevice
    return process
  }
}
