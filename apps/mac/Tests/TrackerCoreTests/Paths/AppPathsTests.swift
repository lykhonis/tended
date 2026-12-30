import Testing
import TrackerCore

@Suite struct AppPathsTests {
  private let release = AppPaths(bundleName: "Tended", homeDirectory: "/Users/sample")
  private let debug = AppPaths(bundleName: "Tended Dev", homeDirectory: "/Users/sample")

  @Test func everyPathComesFromTheBundleNameAndTheHomeFolder() {
    #expect(release.applicationSupport == "/Users/sample/Library/Application Support/Tended")
    #expect(release.database == "/Users/sample/Library/Application Support/Tended/tracker.sqlite")
    #expect(release.spool == "/Users/sample/Library/Application Support/Tended/spool")
    #expect(release.unreadSpool == "/Users/sample/Library/Application Support/Tended/unread")
    #expect(release.checkLocation == "/Users/sample/Library/Application Support/Tended/check")
    #expect(release.staging == "/Users/sample/Library/Application Support/Tended/staging")
    #expect(release.configuration == "/Users/sample/.config/tended")
    #expect(release.pluginFolderName == "tended")
  }

  @Test func aDebugBuildSharesNoFolderWithTheRelease() {
    #expect(debug.applicationSupport == "/Users/sample/Library/Application Support/Tended Dev")
    #expect(debug.database == "/Users/sample/Library/Application Support/Tended Dev/tracker.sqlite")
    #expect(debug.spool == "/Users/sample/Library/Application Support/Tended Dev/spool")
    #expect(debug.unreadSpool == "/Users/sample/Library/Application Support/Tended Dev/unread")
    #expect(debug.checkLocation == "/Users/sample/Library/Application Support/Tended Dev/check")
    #expect(debug.staging == "/Users/sample/Library/Application Support/Tended Dev/staging")
    #expect(debug.configuration == "/Users/sample/.config/tended-dev")
    #expect(debug.pluginFolderName == "tended-dev")
  }

  @Test func theConfigurationFolderFollowsXDGConfigHome() throws {
    let paths = try AppPaths(
      bundleName: "Tended Dev", homeDirectory: "/Users/sample", environment: ["XDG_CONFIG_HOME": "/work/config"])
    #expect(paths.configuration == "/work/config/tended-dev")
    #expect(paths.applicationSupport == debug.applicationSupport)
  }

  @Test func anEmptyXDGConfigHomeCountsAsNotSet() throws {
    let paths = try AppPaths(bundleName: "Tended", homeDirectory: "/Users/sample", environment: ["XDG_CONFIG_HOME": ""])
    #expect(paths == release)
  }

  @Test func insideTheSeparateOpencodeEveryFolderIsInItsFolder() throws {
    for bundleName in ["Tended", "Tended Dev"] {
      let paths = try AppPaths(
        bundleName: bundleName, homeDirectory: "/Users/sample",
        environment: ["TRACKER_SANDBOX": "/tmp/sandbox", "XDG_CONFIG_HOME": "/work/config"])
      #expect(paths.applicationSupport == "/tmp/sandbox/app-support")
      #expect(paths.database == "/tmp/sandbox/app-support/tracker.sqlite")
      #expect(paths.spool == "/tmp/sandbox/app-support/spool")
      #expect(paths.unreadSpool == "/tmp/sandbox/app-support/unread")
      #expect(paths.checkLocation == "/tmp/sandbox/app-support/check")
      #expect(paths.staging == "/tmp/sandbox/app-support/staging")
      #expect(paths.configuration == "/tmp/sandbox/app-config")
    }
  }

  @Test func theSeparateOpencodeChangesNoNameOfThePluginFolder() throws {
    let paths = try AppPaths(
      bundleName: "Tended Dev", homeDirectory: "/Users/sample", environment: ["TRACKER_SANDBOX": "/tmp/sandbox"])
    #expect(paths.pluginFolderName == debug.pluginFolderName)
  }

  @Test(arguments: ["", " ", "sandbox", "./sandbox", "~/sandbox"])
  func aSandboxWithoutAnAbsolutePathGivesNoFolders(value: String) {
    let environment = ["TRACKER_SANDBOX": value]
    #expect(throws: SandboxError.notAbsolute(value)) { try AppPaths.sandbox(in: environment) }
    #expect(throws: SandboxError.notAbsolute(value)) {
      try AppPaths(bundleName: "Tended", homeDirectory: "/Users/sample", environment: environment)
    }
  }

  @Test func withoutASandboxTheFoldersAreThoseOfTheOwner() throws {
    #expect(try AppPaths.sandbox(in: [:]) == nil)
    #expect(try AppPaths(bundleName: "Tended", homeDirectory: "/Users/sample", environment: [:]) == release)
  }
}
