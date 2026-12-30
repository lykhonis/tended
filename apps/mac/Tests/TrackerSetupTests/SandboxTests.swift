import Foundation
import Testing
import TrackerCore
import TrackerSetup
import TrackerTestSupport

private let sandbox = ProcessInfo.processInfo.environment["TRACKER_SANDBOX"]

/// The real plugin in the separate opencode, whose server runs before the plugin is there.
@Suite(.enabled(if: sandbox != nil, "runs only inside the separate opencode")) struct SandboxTests {
  @Test func theInstalledPluginAndSkillAreListedByARunningServer() async throws {
    let sandbox = try #require(sandbox)
    let opencode = OpencodeCommand(
      environment: ProcessInfo.processInfo.environment, loginShell: "/usr/bin/false", processExists: { _ in true })
    let config = try await opencode.configDirectory()
    try #require(TemporaryFolder.resolved(config).hasPrefix("\(TemporaryFolder.resolved(sandbox))/"))
    #expect(try await opencode.version().contains(/^\d+\.\d+\.\d+/))

    let folder = try TemporaryFolder()
    let bundled = "\(folder.path)/plugin"
    try copyPlugin(to: bundled)
    let paths = AppPaths(bundleName: "Tended Dev", homeDirectory: "\(sandbox)/app-home")
    let installer = PluginInstaller(
      opencode: opencode, files: SystemSetupFiles(), paths: paths, bundledPlugin: bundled,
      productName: "Tended Dev", environment: ProcessInfo.processInfo.environment,
      wait: { try await Task.sleep(for: $0) })
    for file in ["opencode.jsonc", "cli.json"] {
      try FileManager.default.copyItem(
        at: Fixtures.url("opencode-config/\(file)"), to: URL(filePath: "\(config)/\(file)"))
    }
    let before = try Snapshot(config)
    let (plugin, skill) = ("plugins/\(paths.pluginFolderName)", "skills/\(paths.pluginFolderName)")
    let body = "# Sample guide\n"
    let listed = SkillList.Entry(
      id: paths.pluginFolderName, name: "Tended Dev configuration",
      description: "Read or change the Tended Dev time tracking configuration: "
        + "clients, projects, folder rules, rates and limits.",
      path: "\(try TemporaryFolder.resolved(config))/\(skill)/SKILL.md", content: body)

    // The second round finds the check location loaded, without the plugin.
    for round in 1...2 {
      #expect(try await installer.check() == .notInstalled)
      #expect(try await installer.skillState(body: body) == .notInstalled)
      try await installer.install(installer.plan(skillBody: body))
      #expect(try await installer.check() == .installed, "round \(round)")
      #expect(try await installer.skillState(body: body) == .installed)
      #expect(try await Self.isListed(listed, true, opencode), "round \(round)")
      #expect(try FileManager.default.contentsOfDirectory(atPath: paths.checkLocation).isEmpty)
      #expect(
        try Snapshot(config).leavingOut(plugin).leavingOut("plugins").leavingOut(skill).leavingOut("skills") == before)
      try await installer.remove()
      #expect(try await installer.check() == .notInstalled)
      #expect(try await Self.isListed(listed, false, opencode), "round \(round)")
      let after = try Snapshot(config)
      #expect(after.only("plugins").names.isEmpty && after.only("skills").names.isEmpty)
      #expect(after.leavingOut("plugins").leavingOut("skills") == before)
    }
  }

  /// A registration that a dead service left. opencode alone would start a new one in its place.
  @Test func aDeadServiceIsNotStartedAgain() async throws {
    let sandbox = try #require(sandbox)
    let folder = try TemporaryFolder()
    let (state, bin) = ("\(folder.path)/state/opencode", "\(folder.path)/bin")
    for path in [state, bin] {
      try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }
    let left = Data(#"{ "id": "a", "version": "1.0.0", "url": "http://127.0.0.1:9", "pid": 1 }"#.utf8)
    try left.write(to: URL(filePath: "\(state)/service.json"))
    // The real program with folders of its own, without the wrapper that would send it to the server of the sandbox.
    let program = try String(contentsOfFile: "\(sandbox)/real-opencode", encoding: .utf8)
    let folders = ["HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME"]
      .map { "\($0)='\(folder.path)\($0 == "XDG_STATE_HOME" ? "/state" : "")'" }.joined(separator: " ")
    try Data("#!/bin/sh\nexec /usr/bin/env \(folders) '\(program)' \"$@\"\n".utf8)
      .write(to: URL(filePath: "\(bin)/opencode"))
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: "\(bin)/opencode")
    let opencode = OpencodeCommand(
      environment: ["PATH": bin, "TRACKER_SANDBOX": sandbox], loginShell: "/usr/bin/false", processExists: { _ in true }
    )

    await #expect(throws: OpencodeError.notRunning) { try await opencode.run(["api", "plugin.list"]) }
    #expect(try Data(contentsOf: URL(filePath: "\(state)/service.json")) == left)
    try FileManager.default.removeItem(atPath: "\(state)/service.json")
    await #expect(throws: OpencodeError.notRunning) { try await opencode.run(["api", "plugin.list"]) }
    #expect(try FileManager.default.contentsOfDirectory(atPath: state).isEmpty)
  }

  private struct SkillList: Decodable {
    struct Entry: Decodable, Equatable { let id, name, description, path, content: String }
    let data: [Entry]
  }

  /// Whether opencode lists the skill, or no longer does, within some seconds.
  private static func isListed(
    _ skill: SkillList.Entry, _ expected: Bool, _ opencode: OpencodeCommand
  ) async throws -> Bool {
    let location = FileManager.default.temporaryDirectory.path(percentEncoded: false)
    for _ in 1...20 {
      let answer = try await opencode.run(["api", "skill.list", "--param", "location[directory]=\(location)"])
      let list = try JSONDecoder().decode(SkillList.self, from: answer.stdout).data
      // An empty list says that opencode has not loaded the location yet: it always lists skills of its own.
      let isListed = list.contains { $0.id == skill.id }
      if !list.isEmpty, isListed == expected { return !expected || list.contains(skill) }
      try await Task.sleep(for: .seconds(1))
    }
    return false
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
