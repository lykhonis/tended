import Foundation

/// The folder of the separate opencode is asked for and makes no sense. The app must not go on with it, because without
/// that folder it would use those of the owner.
public enum SandboxError: Error, Equatable {
  /// `TRACKER_SANDBOX` is set to this value.
  case notAbsolute(String)
}

/// Every folder of the app, derived from its bundle name, so builds with different names never share one. Inside
/// the separate opencode they are in its folder.
public struct AppPaths: Sendable, Equatable {
  public let applicationSupport: String
  public let database: String
  /// Where the plugin writes what it records.
  public let spool: String
  /// Where a finished spool file waits for a version of the app that can read all of it.
  public let unreadSpool: String
  public let configuration: String
  /// The name of the plugin's folder inside the plugin folder of opencode.
  public let pluginFolderName: String
  /// An empty folder, used only as the location of the plugin check.
  public let checkLocation: String
  /// Where the plugin folder is built and where a removed one goes. It is empty between operations.
  public let staging: String

  /// The folder of the separate opencode the app runs in, or `nil` when it runs in none.
  public static func sandbox(in environment: [String: String]) throws(SandboxError) -> String? {
    guard let folder = environment["TRACKER_SANDBOX"] else { return nil }
    guard folder.hasPrefix("/") else { throw .notAbsolute(folder) }
    return folder
  }

  public init(bundleName: String, homeDirectory: String, environment: [String: String]) throws(SandboxError) {
    self.init(
      bundleName: bundleName, homeDirectory: homeDirectory, sandbox: try Self.sandbox(in: environment),
      configurationHome: environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 })
  }

  /// Outside the separate opencode, with the usual place for configuration.
  public init(bundleName: String, homeDirectory: String) {
    self.init(bundleName: bundleName, homeDirectory: homeDirectory, sandbox: nil, configurationHome: nil)
  }

  private init(bundleName: String, homeDirectory: String, sandbox: String?, configurationHome: String?) {
    let folderName = bundleName.lowercased().replacing(" ", with: "-")
    applicationSupport =
      sandbox.map { "\($0)/app-support" } ?? "\(homeDirectory)/Library/Application Support/\(bundleName)"
    database = "\(applicationSupport)/tracker.sqlite"
    spool = "\(applicationSupport)/spool"
    unreadSpool = "\(applicationSupport)/unread"
    checkLocation = "\(applicationSupport)/check"
    staging = "\(applicationSupport)/staging"
    configuration =
      sandbox.map { "\($0)/app-config" } ?? "\(configurationHome ?? "\(homeDirectory)/.config")/\(folderName)"
    pluginFolderName = folderName
  }
}
