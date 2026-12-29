import Foundation
import Testing
import TrackerCore
import TrackerSetup

/// Whose folder it is decides what the app may do with it. None of these cases asks opencode.
@Suite struct PluginOwnershipTests {
  struct Folder: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let files: [String: String]
  }

  private static let foreign = [
    Folder(testDescription: "an empty folder", files: [:]),
    Folder(testDescription: "neither file", files: ["src/index.ts": ""]),
    Folder(testDescription: "a package of another name", files: ["package.json": SetupBench.manifest(name: "other")]),
    Folder(testDescription: "a package that is not JSON", files: ["package.json": "tended"]),
    Folder(testDescription: "a package without a name", files: ["package.json": #"{ "version": "0.1.0" }"#]),
    Folder(testDescription: "an install file with one field", files: ["install.json": #"{ "version": "0.1.0" }"#]),
    Folder(
      testDescription: "an install file with a number",
      files: ["install.json": #"{ "spoolDirectory": "/work/spool", "version": 1 }"#]),
  ]

  private static let damaged = [
    Folder(testDescription: "no install file", files: ["package.json": SetupBench.manifest(), "src/index.ts": ""]),
    Folder(
      testDescription: "an install file that is not JSON",
      files: ["package.json": SetupBench.manifest(), "install.json": #"{ "spool"#]),
    Folder(testDescription: "no package", files: ["install.json": SetupBench.installFile(), "src/index.ts": ""]),
    Folder(
      testDescription: "a package that is not JSON",
      files: ["package.json": "{", "install.json": SetupBench.installFile()]),
  ]

  private let bench: SetupBench

  init() throws {
    bench = try SetupBench()
  }

  @Test(arguments: foreign)
  func aFolderWithoutASignOfOursIsNeverChanged(folder: Folder) async throws {
    let plan = try await bench.installer().plan()
    try bench.putFolder(folder.files)
    try await expectNeverChanged(plan)
  }

  @Test func aSymbolicLinkIsNeverChanged() async throws {
    let plan = try await bench.installer().plan()
    for (name, content) in ["package.json": SetupBench.manifest(), "install.json": SetupBench.installFile()] {
      try bench.write("\(bench.root)/elsewhere/\(name)", content)
    }
    try FileManager.default.createSymbolicLink(
      atPath: bench.installed, withDestinationPath: "\(bench.root)/elsewhere")
    try await expectNeverChanged(plan)
  }

  @Test func aLinkToNothingIsNeverChanged() async throws {
    let plan = try await bench.installer().plan()
    try FileManager.default.createSymbolicLink(atPath: bench.installed, withDestinationPath: "\(bench.root)/nothing")
    try await expectNeverChanged(plan)
  }

  @Test func aFileOfThatNameIsNeverChanged() async throws {
    let plan = try await bench.installer().plan()
    try bench.write(bench.installed, "kept")
    try await expectNeverChanged(plan)
  }

  @Test(arguments: damaged)
  func aDamagedFolderOfOursIsRepaired(folder: Folder) async throws {
    try bench.putFolder(folder.files)
    try bench.write("\(bench.installed)/src/old.ts", "")
    #expect(try await bench.installer().check() == .damaged)
    #expect(bench.opencode.calls.isEmpty)
    try await bench.install()
    #expect(!bench.exists("\(bench.installed)/src/old.ts"))
    bench.opencode.answer([try bench.answer("active")])
    #expect(try await bench.installer().check() == .installed)
  }

  @Test(arguments: damaged)
  func aDamagedFolderOfOursIsRemoved(folder: Folder) async throws {
    let before = try bench.configuration()
    try bench.putFolder(folder.files)
    try await bench.installer().remove()
    #expect(try bench.configuration() == before)
  }

  @Test func aRemoveFollowsNoLinkInsideTheFolder() async throws {
    try bench.write("\(bench.root)/elsewhere/kept.txt", "kept")
    try bench.putFolder(["package.json": SetupBench.manifest()])
    try FileManager.default.createSymbolicLink(
      atPath: "\(bench.installed)/link", withDestinationPath: "\(bench.root)/elsewhere")
    try await bench.installer().remove()
    #expect(!bench.exists(bench.installed))
    #expect(bench.exists("\(bench.root)/elsewhere/kept.txt"))
  }

  @Test func anotherVersionIsOutdatedWithoutAskingOpencode() async throws {
    try bench.putFolder([
      "package.json": SetupBench.manifest(version: "0.0.9"),
      "install.json": SetupBench.installFile(version: "0.0.9"),
    ])
    #expect(try await bench.installer().check() == .outdated)
    #expect(bench.opencode.calls.isEmpty)
  }

  private func expectNeverChanged(_ plan: InstallPlan) async throws {
    let before = try bench.everything()
    #expect(try await bench.installer().check() == .foreignFolder)
    await #expect(throws: InstallError.foreignFolder) { try await bench.installer().plan() }
    await #expect(throws: InstallError.foreignFolder) { try await bench.installer().install(plan) }
    await #expect(throws: InstallError.foreignFolder) { try await bench.installer().remove() }
    #expect(bench.opencode.calls.isEmpty)
    #expect(try bench.everything() == before)
  }
}
