import Foundation

/// Every folder of the app, derived from its bundle name, so builds with different names never share one.
public struct AppPaths: Sendable, Equatable {
  public let applicationSupport: String
  public let database: String
  /// Where the plugin writes what it records.
  public let spool: String
  public let configuration: String
  /// The name of the plugin's folder inside the plugin folder of opencode.
  public let pluginFolderName: String
  /// An empty folder, used only as the location of the plugin check.
  public let checkLocation: String
  /// Where the plugin folder is built and where a removed one goes. It is empty between operations.
  public let staging: String

  public init(bundleName: String, homeDirectory: String, environment: [String: String]) {
    let folderName = bundleName.lowercased().replacing(" ", with: "-")
    let configurationHome = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 }

    applicationSupport = "\(homeDirectory)/Library/Application Support/\(bundleName)"
    database = "\(applicationSupport)/tracker.sqlite"
    spool = "\(applicationSupport)/spool"
    checkLocation = "\(applicationSupport)/check"
    staging = "\(applicationSupport)/staging"
    configuration = "\(configurationHome ?? "\(homeDirectory)/.config")/\(folderName)"
    pluginFolderName = folderName
  }
}
