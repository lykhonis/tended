import Foundation
import Testing
import TrackerCore
import TrackerReport
import TrackerSetup

@testable import TrackerApp

@MainActor @Suite struct RealInstallTests {
  @Test func afterAnInstallTheNoticeOfTheRemovalBeforeIsGone() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let config = root.appending(path: "config")
    let bundled = root.appending(path: "plugin")
    for folder in [config, bundled.appending(path: "src"), root.appending(path: "home")] {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    try Data(#"{ "name": "tended", "version": "0.1.0", "type": "module", "files": ["src"] }"#.utf8)
      .write(to: bundled.appending(path: "package.json"))
    try Data("export default {};\n".utf8).write(to: bundled.appending(path: "src/index.ts"))
    let paths = AppPaths(bundleName: "Tended Dev", homeDirectory: root.appending(path: "home").path)
    let installer = PluginInstaller(
      opencode: StoppedOpencode(config: config.path), files: SystemSetupFiles(), paths: paths,
      bundledPlugin: bundled.path, productName: "Tended Dev", environment: ["TRACKER_SANDBOX": root.path],
      wait: { _ in })
    let bench = HealthBench(installing: installer, paths: paths)
    let records = PreviewRecords()
    let skill = SkillModel(
      services: AppServices(
        store: bench.store, installer: installer, spoolStatus: { SpoolStatus(folder: .ok, liveServerWriters: 0) },
        opencodeProcess: { nil }, activity: bench.activity, readSpool: {}, watchPresence: {},
        config: FakeConfigService(), calculation: records, corrections: records, imports: records, snapshots: records,
        importer: FakeHistoryImporter(), reports: ReportService(calculation: records, snapshots: records),
        skills: installer, configPaths: AppServices.samplePaths, productName: "Tended Dev"),
      health: bench.model, canChangePlugin: true)

    func install() async {
      await skill.prepareInstall()
      #expect(skill.confirmation != nil)
      await skill.confirmInstall()
      #expect(skill.state == .installed && skill.banner == nil)
    }

    await bench.model.check()
    await skill.look()
    await install()
    await skill.remove()
    #expect(skill.state == .notInstalled)
    #expect(bench.model.banners.first?.explanation.text.hasPrefix("Plugin and skill removed.") == true)
    await install()
    #expect(bench.model.banners.isEmpty)
  }
}

private struct StoppedOpencode: OpencodeRunning {
  let config: String

  func run(_ arguments: [String]) async throws -> CommandOutput { throw OpencodeError.notRunning }
  func version() async throws -> String { "2.6.7" }
  func configDirectory() async throws -> String { config }
}
