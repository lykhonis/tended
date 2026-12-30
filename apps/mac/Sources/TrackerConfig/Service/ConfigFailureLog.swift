import Foundation
import os

public enum ConfigFailureLog {
  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "tracker", category: "configuration")

  /// Writes the kind of the error to the system log. Its description stays out, because it can hold text of the file.
  @Sendable public static func report(_ error: any Error) {
    let error = error as NSError
    logger.error("\(error.domain, privacy: .public) \(error.code, privacy: .public)")
  }
}
