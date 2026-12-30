import Foundation
import Testing
import TrackerCore
import TrackerSetup

/// What the app reads from the plugin it carries, and what it writes beside it.
@Suite struct PluginContentTests {
  private let bench: SetupBench

  init() throws {
    bench = try SetupBench()
  }

  @Test func theInstallFileHasTheseBytes() async throws {
    try await bench.install()
    let content = try String(contentsOfFile: "\(bench.installed)/install.json", encoding: .utf8)
    #expect(
      content == """
        {
          "spoolDirectory" : "\(bench.paths.spool)",
          "version" : "\(SetupBench.version)"
        }
        """)
  }

  @Test(arguments: ["src/index.ts", "src/views/view.ts", "package.json"])
  func aShippedFileOfTheSameVersionThatChangedIsOutdated(file: String) async throws {
    try await bench.install()
    bench.opencode.answer([try bench.answer("active")])
    #expect(try await bench.installer().check() == .installed)
    let content = try String(contentsOfFile: "\(bench.bundled)/\(file)", encoding: .utf8)
    try bench.write("\(bench.bundled)/\(file)", content + "\n")
    #expect(try await bench.installer().check() == .outdated)
    #expect(bench.opencode.calls.count == 1)
    try await bench.install()
    #expect(try await bench.installer().check() == .installed)
  }

  @Test func aFileThatIsNewOrGoneIsOutdated() async throws {
    try await bench.install()
    bench.opencode.answer([try bench.answer("active")])
    try FileManager.default.removeItem(atPath: "\(bench.installed)/src/index.ts")
    #expect(try await bench.installer().check() == .outdated)
    try await bench.install()
    try bench.write("\(bench.bundled)/src/new.ts", "export const added = 1;\n")
    #expect(try await bench.installer().check() == .outdated)
  }

  @Test func anotherSpoolFolderIsOutdated() async throws {
    try await bench.install()
    try bench.write("\(bench.installed)/install.json", SetupBench.installFile())
    #expect(try await bench.installer().check() == .outdated)
    #expect(bench.opencode.calls.isEmpty)
  }

  @Test func whatFinderLeavesInTheFolderDoesNotCount() async throws {
    try await bench.install()
    try bench.write("\(bench.installed)/.DS_Store", "")
    bench.opencode.answer([try bench.answer("active")])
    #expect(try await bench.installer().check() == .installed)
  }

  @Test(arguments: ["{", #"{ "version": "0.1.0" }"#, #"{ "name": "tended" }"#])
  func withoutAReadableManifestInTheAppNothingChanges(manifest: String) async throws {
    try await bench.install()
    let plan = try await bench.installer().plan()
    try bench.write("\(bench.bundled)/package.json", manifest)
    let before = try bench.everything()
    await #expect(throws: DecodingError.self) { try await bench.installer().plan() }
    await #expect(throws: DecodingError.self) { try await bench.installer().install(plan) }
    await #expect(throws: DecodingError.self) { try await bench.installer().check() }
    await #expect(throws: DecodingError.self) { try await bench.installer().remove() }
    #expect(bench.opencode.calls.isEmpty)
    #expect(try bench.everything() == before)
  }
}
