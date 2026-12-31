import Foundation
import System
import Testing
import TrackerCore
import TrackerSetup

/// Whose folder it is decides what the app may do with it, and a skill that is not ours stops nothing else.
@Suite struct SkillOwnershipTests {
  struct Folder: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let files: [String: String]
  }

  private static let named = "---\nname: Tended Dev configuration\ndescription: old\n---\nold\n"
  /// As a build that took the name from the package of the plugin wrote it.
  private static let namedEarlier = "---\nname: Tended configuration\ndescription: old\n---\nold\n"
  private static let marked = #"{ "skill": "tended-dev" }"#

  private static let foreign = [
    Folder(testDescription: "an empty folder", files: [:]),
    Folder(testDescription: "neither file", files: ["notes.md": "kept"]),
    Folder(testDescription: "a skill of another name", files: ["SKILL.md": "---\nname: other\n---\n"]),
    Folder(testDescription: "a longer name", files: ["SKILL.md": "---\nname: Tended Dev configuration 2\n---\n"]),
    Folder(testDescription: "no front matter", files: ["SKILL.md": "name: Tended Dev configuration\n"]),
    Folder(
      testDescription: "our name in the body",
      files: ["SKILL.md": "---\nname: other\n---\nname: Tended Dev configuration\n"]),
    Folder(
      testDescription: "our name below another key",
      files: ["SKILL.md": "---\nmeta:\n  name: Tended Dev configuration\n---\n"]),
    Folder(
      testDescription: "front matter without an end", files: ["SKILL.md": "---\nname: Tended Dev configuration\n"]),
    Folder(testDescription: "another skill in the install file", files: ["install.json": #"{ "skill": "other" }"#]),
    Folder(testDescription: "an install file with a number", files: ["install.json": #"{ "skill": 1 }"#]),
    Folder(testDescription: "the install file of a plugin", files: ["install.json": SetupBench.installFile()]),
    Folder(testDescription: "only the earlier name", files: ["SKILL.md": namedEarlier]),
  ]

  private static let damaged = [
    Folder(testDescription: "the earlier name", files: ["SKILL.md": namedEarlier, "install.json": marked]),
    Folder(testDescription: "no install file", files: ["SKILL.md": named, "old.md": ""]),
    Folder(testDescription: "other line ends", files: ["SKILL.md": named.replacing("\n", with: "\r\n")]),
    Folder(testDescription: "an install file that is not JSON", files: ["SKILL.md": named, "install.json": "{"]),
    Folder(testDescription: "only the install file", files: ["install.json": marked]),
    Folder(testDescription: "another name", files: ["SKILL.md": "---\nname: other\n---\n", "install.json": marked]),
  ]

  private let bench: SetupBench

  init() throws {
    bench = try SetupBench()
  }

  // MARK: Not ours

  @Test(arguments: foreign)
  func aFolderWithoutASignOfOursIsLeftAsItIs(folder: Folder) async throws {
    let plan = try await bench.installer().plan(skillBody: SetupBench.skillBody)
    try bench.putFolder(folder.files, at: bench.skill)
    try await expectLeftAsItIs(plan)
  }

  @Test func aLinkToASkillOfOursIsLeftAsItIs() async throws {
    let plan = try await bench.installer().plan(skillBody: SetupBench.skillBody)
    try bench.write("\(bench.root)/elsewhere/SKILL.md", Self.named)
    try bench.write("\(bench.root)/elsewhere/install.json", Self.marked)
    try FileManager.default.createDirectory(atPath: bench.skills, withIntermediateDirectories: false)
    try FileManager.default.createSymbolicLink(atPath: bench.skill, withDestinationPath: "\(bench.root)/elsewhere")
    try await expectLeftAsItIs(plan)
    #expect(try bench.names(in: "\(bench.root)/elsewhere") == ["SKILL.md", "install.json"])
  }

  @Test func aFileOfThatNameIsLeftAsItIs() async throws {
    let plan = try await bench.installer().plan(skillBody: SetupBench.skillBody)
    try bench.write(bench.skill, "kept")
    try await expectLeftAsItIs(plan)
  }

  @Test func somethingElseInThePlaceOfTheSkillsFolderStopsNoRemoval() async throws {
    try bench.write(bench.skills, "kept")
    let before = try bench.configuration()
    try await bench.install()
    #expect(try await bench.installer().skillState(body: SetupBench.skillBody) == .notInstalled)
    try await bench.installer().remove()
    #expect(try bench.configuration() == before)
    await #expect(throws: Errno.notDirectory) {
      try await bench.installer().plan(skillBody: SetupBench.skillBody)
    }
  }

  /// `confirmed` is a plan with the skill, from before something else took its place.
  private func expectLeftAsItIs(_ confirmed: InstallPlan) async throws {
    let before = try bench.configuration()
    #expect(try await bench.installer().skillState(body: SetupBench.skillBody) == .placeTaken(path: bench.skill))
    await #expect(throws: InstallError.foreignFolder) { try await bench.installer().install(confirmed) }
    #expect(try bench.configuration() == before)

    let plan = try await bench.installer().plan(skillBody: SetupBench.skillBody)
    #expect(try await plan == bench.installer().plan())
    try await bench.installer().install(plan)
    #expect(try bench.configuration().leavingOut(bench.installedName) == before)
    #expect(
      try await bench.installer().remove()
        == RemovalResult(projectLeftInOpencode: nil, pluginRemoved: true, skillRemoved: false))
    #expect(try bench.configuration() == before)
  }

  // MARK: Damaged

  @Test(arguments: damaged)
  func aDamagedSkillOfOursIsReplaced(folder: Folder) async throws {
    try bench.putFolder(folder.files, at: bench.skill)
    #expect(try await bench.installer().skillState(body: SetupBench.skillBody) == .damaged)
    try await bench.installWithSkill()
    #expect(try bench.names(in: bench.skill) == ["SKILL.md", "install.json"])
    #expect(try await bench.installer().skillState(body: SetupBench.skillBody) == .installed)
  }

  @Test(arguments: damaged)
  func aDamagedSkillOfOursIsRemoved(folder: Folder) async throws {
    let before = try bench.configuration()
    try bench.putFolder(folder.files, at: bench.skill)
    #expect(
      try await bench.installer().remove()
        == RemovalResult(projectLeftInOpencode: nil, pluginRemoved: false, skillRemoved: true))
    #expect(try bench.configuration().leavingOut("skills") == before)
    #expect(try bench.names(in: bench.skills).isEmpty)
  }

  // MARK: A plugin that is not ours

  @Test func besideAForeignPluginNothingIsInstalledOrRemoved() async throws {
    let plan = try await bench.installer().plan(skillBody: SetupBench.skillBody)
    try await bench.installWithSkill()
    try bench.putFolder(["notes.txt": "kept"])
    let before = try bench.configuration()
    await #expect(throws: InstallError.foreignFolder) {
      try await bench.installer().plan(skillBody: SetupBench.skillBody)
    }
    await #expect(throws: InstallError.foreignFolder) { try await bench.installer().install(plan) }
    await #expect(throws: InstallError.foreignFolder) { try await bench.installer().remove() }
    #expect(try bench.configuration() == before)
  }
}
