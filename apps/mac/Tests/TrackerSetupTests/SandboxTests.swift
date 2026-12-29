import Foundation
import Testing
import TrackerCore
import TrackerSetup
import TrackerTestSupport

private let sandbox = ProcessInfo.processInfo.environment["TRACKER_SANDBOX"]

/// The real plugin in the separate opencode, whose server runs before the plugin is there.
@Suite(.enabled(if: sandbox != nil, "runs only inside the separate opencode")) struct SandboxTests {
  @Test func theInstalledPluginIsLoadedByARunningServer() async throws {
    let sandbox = try #require(sandbox)
    let opencode = OpencodeCommand(
      environment: ProcessInfo.processInfo.environment, loginShell: "/usr/bin/false")
    let config = try await opencode.configDirectory()
    try #require(TemporaryFolder.resolved(config).hasPrefix("\(TemporaryFolder.resolved(sandbox))/"))
    #expect(try await opencode.version().contains(/^\d+\.\d+\.\d+/))

    let folder = try TemporaryFolder()
    let bundled = "\(folder.path)/plugin"
    try copyPlugin(to: bundled)
    let paths = AppPaths(bundleName: "Tended Dev", homeDirectory: "\(sandbox)/app-home", environment: [:])
    let installer = PluginInstaller(
      opencode: opencode, files: SystemSetupFiles(), paths: paths, bundledPlugin: bundled,
      environment: ProcessInfo.processInfo.environment, wait: { try await Task.sleep(for: $0) })
    for file in ["opencode.jsonc", "cli.json"] {
      try FileManager.default.copyItem(
        at: Fixtures.url("opencode-config/\(file)"), to: URL(filePath: "\(config)/\(file)"))
    }
    let before = try Snapshot(config)
    let name = "plugins/\(paths.pluginFolderName)"

    // The second round finds the check location loaded, without the plugin.
    for round in 1...2 {
      #expect(try await installer.check() == .notInstalled)
      try await installer.install(installer.plan())
      #expect(try await installer.check() == .installed, "round \(round)")
      #expect(try FileManager.default.contentsOfDirectory(atPath: paths.checkLocation).isEmpty)
      #expect(try Snapshot(config).leavingOut(name).leavingOut("plugins") == before)
      try await installer.remove()
      #expect(try await installer.check() == .notInstalled)
      #expect(try Snapshot(config).leavingOut("plugins") == before)
    }
  }

  /// Copies what the plugin ships, as the app bundle does.
  private func copyPlugin(to destination: String) throws {
    struct Manifest: Decodable { let files: [String] }
    let source = Fixtures.url("../opencode-plugin").standardizedFileURL
    let manifest = try JSONDecoder().decode(
      Manifest.self, from: Data(contentsOf: source.appending(path: "package.json")))
    try FileManager.default.createDirectory(atPath: destination, withIntermediateDirectories: false)
    for entry in ["package.json"] + manifest.files {
      try FileManager.default.copyItem(
        at: source.appending(path: entry), to: URL(filePath: "\(destination)/\(entry)"))
    }
  }
}
