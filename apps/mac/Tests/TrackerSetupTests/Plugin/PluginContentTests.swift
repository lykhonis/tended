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
