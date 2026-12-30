import Foundation
import Synchronization
import TrackerCore
import TrackerSetup
import TrackerTestSupport

/// A copy of the sample configuration folder, a plugin as the app carries it, and the folders of the app, all in a
/// temporary folder. That folder also stands for the separate opencode, so a debug build changes nothing outside it.
final class SetupBench: Sendable {
  static let version = "0.1.0"
  static let pluginFiles = ["package.json", "src/index.ts", "src/views/view.ts"]
  static let skillBody = "# Sample guide\n\nEdit `config.yaml`: é, 時間.\n"

  let paths: AppPaths
  let config: String
  let bundled: String
  let opencode: FakeOpencode
  private let folder: TemporaryFolder
  private let waited = Mutex<[Duration]>([])

  var root: String { folder.path }
  var plugins: String { "\(config)/plugins" }
  var installed: String { "\(plugins)/\(paths.pluginFolderName)" }
  /// Relative to the configuration folder, as in a snapshot of it.
  var installedName: String { "plugins/\(paths.pluginFolderName)" }
  var skills: String { "\(config)/skills" }
  var skill: String { "\(skills)/\(paths.pluginFolderName)" }
  /// Relative to the configuration folder, as in a snapshot of it.
  var skillName: String { "skills/\(paths.pluginFolderName)" }
  var lockFile: String { "\(paths.applicationSupport)/installer.lock" }
  var waits: [Duration] { waited.withLock { $0 } }

  private init(_ folder: TemporaryFolder) {
    self.folder = folder
    config = "\(folder.path)/config/opencode"
    bundled = "\(folder.path)/bundle/plugin"
    paths = AppPaths(bundleName: "Tended Dev", homeDirectory: "\(folder.path)/home")
    opencode = FakeOpencode(config: config)
  }

  /// The bench of another process.
  convenience init(of root: String) {
    self.init(TemporaryFolder(of: root))
  }

  convenience init() throws {
    self.init(try TemporaryFolder())
    for parent in ["config", "bundle", "home"] {
      try FileManager.default.createDirectory(atPath: "\(root)/\(parent)", withIntermediateDirectories: false)
    }
    try FileManager.default.copyItem(at: Fixtures.url("opencode-config"), to: URL(filePath: config))
    try write("\(bundled)/package.json", Self.manifest())
    try write("\(bundled)/src/index.ts", "export default {};\n")
    try write("\(bundled)/src/views/view.ts", "export const view = 1;\n")
  }

  static func manifest(name: String = "tended", version: String = SetupBench.version) -> String {
    #"{ "name": "\#(name)", "version": "\#(version)", "type": "module", "files": ["src"] }"#
  }

  static func installFile(version: String = SetupBench.version) -> String {
    #"{ "spoolDirectory": "/work/spool", "version": "\#(version)" }"#
  }

  func installer(
    files: any SetupFiles = ChangingFiles(), opencode: (any OpencodeRunning)? = nil,
    environment: [String: String]? = nil, wait: (@Sendable (Duration) async throws -> Void)? = nil
  ) -> PluginInstaller {
    PluginInstaller(
      opencode: opencode ?? self.opencode, files: files, paths: paths, bundledPlugin: bundled,
      productName: "Tended Dev", environment: environment ?? ["TRACKER_SANDBOX": root],
      wait: wait ?? { [self] duration in waited.withLock { $0.append(duration) } })
  }

  func install() async throws {
    let installer = installer()
    try await installer.install(installer.plan())
  }

  func installWithSkill(_ body: String = SetupBench.skillBody) async throws {
    let installer = installer()
    try await installer.install(installer.plan(skillBody: body))
  }

  func write(_ path: String, _ content: String) throws {
    try FileManager.default.createDirectory(
      atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try Data(content.utf8).write(to: URL(filePath: path))
  }

  /// Puts a folder with these files in the place of the plugin.
  func putFolder(_ files: [String: String]) throws { try putFolder(files, at: installed) }

  func putFolder(_ files: [String: String], at folder: String) throws {
    try? FileManager.default.removeItem(atPath: folder)
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    for (name, content) in files { try write("\(folder)/\(name)", content) }
  }

  /// Installs, and gives what a whole plugin folder of this bench holds.
  func installedWhole() async throws -> Snapshot {
    try await install()
    return try configuration().only(installedName)
  }

  func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }
  func names(in folder: String) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
  }
  func everything() throws -> Snapshot { try Snapshot(root) }
  func configuration() throws -> Snapshot { try Snapshot(config) }

  /// The answer of `plugin.list` in the fixtures, with the installed folder in the place of the sample path.
  func answer(_ name: String, folder: String? = nil) throws -> CommandOutput {
    let text = try String(contentsOf: Fixtures.url("opencode-api/plugin-list/\(name).json"), encoding: .utf8)
    let samplePath = "/work/config/opencode/plugins/tended-dev"
    let stdout = Data(text.replacing(samplePath, with: folder ?? installed).utf8)
    return CommandOutput(exitCode: 0, stdout: stdout, stderr: Data())
  }
}

/// Gives the prepared answers in turn, and the last one again when there are no more.
final class FakeOpencode: OpencodeRunning {
  private struct State {
    var config: String
    var answers: [CommandOutput] = []
    var calls: [[String]] = []
  }

  private let state: Mutex<State>

  init(config: String) {
    state = Mutex(State(config: config))
  }

  var calls: [[String]] { state.withLock { $0.calls } }

  func answer(_ answers: [CommandOutput]) {
    state.withLock { $0.answers = answers }
  }

  func moveConfiguration(to config: String) {
    state.withLock { $0.config = config }
  }

  func run(_ arguments: [String]) async throws -> CommandOutput {
    try state.withLock { state in
      state.calls.append(arguments)
      guard let answer = state.answers.first else { throw OpencodeError.notFound }
      if state.answers.count > 1 { state.answers.removeFirst() }
      return answer
    }
  }

  func version() async throws -> String { "2.6.7" }
  func configDirectory() async throws -> String { state.withLock { $0.config } }
}
