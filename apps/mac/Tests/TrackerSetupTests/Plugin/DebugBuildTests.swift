import Foundation
import Testing
import TrackerCore
import TrackerSetup

/// A debug build changes only the configuration of the separate opencode.
@Suite struct DebugBuildTests {
  private let bench: SetupBench

  init() throws {
    bench = try SetupBench()
  }

  @Test func itChangesNothingWithoutTheSeparateOpencode() async throws {
    try await expectRefused([:])
    try await expectRefused(["TRACKER_SANDBOX": ""])
    try await expectRefused(["TRACKER_SANDBOX": "missing"])
    try await expectRefused(["TRACKER_SANDBOX": "\(bench.root)/missing"])
  }

  @Test func itChangesNoConfigurationOutsideTheSeparateOpencode() async throws {
    for sandbox in ["home", "config/open", "config/opencode/plugins/sample-notes"] {
      try FileManager.default.createDirectory(
        atPath: "\(bench.root)/\(sandbox)", withIntermediateDirectories: true)
      try await expectRefused(["TRACKER_SANDBOX": "\(bench.root)/\(sandbox)"])
    }
  }

  @Test func aLinkInsideDoesNotLeadOutside() async throws {
    let sandbox = "\(bench.root)/sandbox"
    try bench.write("\(sandbox)/opencode/opencode.jsonc", "{}")
    try FileManager.default.createSymbolicLink(
      atPath: "\(sandbox)/opencode/plugins", withDestinationPath: bench.plugins)
    bench.opencode.moveConfiguration(to: "\(sandbox)/opencode")
    try await expectRefused(["TRACKER_SANDBOX": sandbox])

    try FileManager.default.createSymbolicLink(atPath: "\(sandbox)/linked", withDestinationPath: bench.config)
    bench.opencode.moveConfiguration(to: "\(sandbox)/linked")
    try await expectRefused(["TRACKER_SANDBOX": sandbox])
  }

  private func expectRefused(_ environment: [String: String]) async throws {
    let plan = InstallPlan(pluginFolder: bench.installed, paths: [], replacesPlugin: false)
    let before = try bench.everything()
    let installer = bench.installer(environment: environment)
    await #expect(throws: InstallError.outsideSandbox) { try await installer.plan() }
    await #expect(throws: InstallError.outsideSandbox) { try await installer.install(plan) }
    await #expect(throws: InstallError.outsideSandbox) { try await installer.remove() }
    #expect(try bench.everything() == before)
  }
}
