import Testing
import TrackerCore

@Suite struct AppPathsTests {
  private let release = AppPaths(bundleName: "Tended", homeDirectory: "/Users/sample", environment: [:])
  private let debug = AppPaths(bundleName: "Tended Dev", homeDirectory: "/Users/sample", environment: [:])

  @Test func everyPathComesFromTheBundleNameAndTheHomeFolder() {
    #expect(release.applicationSupport == "/Users/sample/Library/Application Support/Tended")
    #expect(release.database == "/Users/sample/Library/Application Support/Tended/tracker.sqlite")
    #expect(release.spool == "/Users/sample/Library/Application Support/Tended/spool")
    #expect(release.checkLocation == "/Users/sample/Library/Application Support/Tended/check")
    #expect(release.staging == "/Users/sample/Library/Application Support/Tended/staging")
    #expect(release.configuration == "/Users/sample/.config/tended")
    #expect(release.pluginFolderName == "tended")
  }

  @Test func aDebugBuildSharesNoFolderWithTheRelease() {
    #expect(debug.applicationSupport == "/Users/sample/Library/Application Support/Tended Dev")
    #expect(debug.database == "/Users/sample/Library/Application Support/Tended Dev/tracker.sqlite")
    #expect(debug.spool == "/Users/sample/Library/Application Support/Tended Dev/spool")
    #expect(debug.checkLocation == "/Users/sample/Library/Application Support/Tended Dev/check")
    #expect(debug.staging == "/Users/sample/Library/Application Support/Tended Dev/staging")
    #expect(debug.configuration == "/Users/sample/.config/tended-dev")
    #expect(debug.pluginFolderName == "tended-dev")
  }

  @Test func theConfigurationFolderFollowsXDGConfigHome() {
    let paths = AppPaths(
      bundleName: "Tended Dev", homeDirectory: "/Users/sample", environment: ["XDG_CONFIG_HOME": "/work/config"])
    #expect(paths.configuration == "/work/config/tended-dev")
    #expect(paths.applicationSupport == debug.applicationSupport)
  }

  @Test func anEmptyXDGConfigHomeCountsAsNotSet() {
    let paths = AppPaths(bundleName: "Tended", homeDirectory: "/Users/sample", environment: ["XDG_CONFIG_HOME": ""])
    #expect(paths == release)
  }
}
