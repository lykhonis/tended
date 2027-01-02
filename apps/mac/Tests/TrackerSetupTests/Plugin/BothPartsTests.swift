import CryptoKit
import Foundation
import Testing
import TrackerSetup

@Suite struct BothPartsTests {
  private static let damagedSkill = [
    "SKILL.md": "---\nname: Tended Dev configuration\ndescription: old\n---\nold\n", "old.md": "",
  ]

  private static let outdatedPlugin = [
    "package.json": SetupBench.manifest(version: "0.0.9"),
    "install.json": SetupBench.installFile(version: "0.0.9"),
    "src/old.ts": "",
  ]

  @Test func anInstallOfThePlugin() async throws {
    try await expectList(Self.pluginInstalled) { bench in try await bench.install() }
  }

  @Test func anInstallOfBoth() async throws {
    try await expectList(Self.bothInstalled) { bench in try await bench.installWithSkill() }
  }

  @Test func aRemovalAfterTheInstallOfThePlugin() async throws {
    try await expectList(Self.pluginRemoved) { bench in
      try await bench.install()
      try await bench.installer().remove()
    }
  }

  @Test func aRemovalAfterTheInstallOfBoth() async throws {
    try await expectList(Self.bothRemoved) { bench in
      try await bench.installWithSkill()
      try await bench.installer().remove()
    }
  }

  @Test func anInstallOfBothOverAnOutdatedPlugin() async throws {
    try await expectList(Self.bothOverOutdated) { bench in
      try bench.putFolder(Self.outdatedPlugin)
      try await bench.installWithSkill()
    }
  }

  @Test func aRemovalWithADamagedSkill() async throws {
    try await expectList(Self.damagedSkillRemoved) { bench in
      try await bench.installWithSkill()
      try bench.putFolder(Self.damagedSkill, at: bench.skill)
      try await bench.installer().remove()
    }
  }

  private func expectList(_ expected: String, _ sequence: (SetupBench) async throws -> Void) async throws {
    let first = try await list(after: sequence)
    let second = try await list(after: sequence)
    #expect(first == second)
    #expect(first == expected)
  }

  private func list(after sequence: (SetupBench) async throws -> Void) async throws -> String {
    let bench = try SetupBench()
    let before = try entries(below: bench.root)
    try await sequence(bench)
    return try entries(below: bench.root).keys.sorted().map { path in
      let entry = try Self.describe(path, in: bench.root)
      let permissions = before[path] == nil ? " \(String(try permissions(of: "\(bench.root)/\(path)"), radix: 8))" : ""
      return "\(path) \(entry)\(permissions)"
    }.joined(separator: "\n")
  }

  private func entries(below root: String) throws -> [String: Bool] {
    Dictionary(
      uniqueKeysWithValues: try FileManager.default.subpathsOfDirectory(atPath: root).map { ($0, true) })
  }

  private func permissions(of path: String) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(atPath: path)
    return (attributes[.posixPermissions] as? Int) ?? -1
  }

  private static func describe(_ path: String, in root: String) throws -> String {
    let full = "\(root)/\(path)"
    let attributes = try FileManager.default.attributesOfItem(atPath: full)
    switch attributes[.type] as? FileAttributeType {
    case .typeDirectory:
      return "folder"
    case .typeSymbolicLink:
      let target = try FileManager.default.destinationOfSymbolicLink(atPath: full)
      return "link to \(target.replacing(root, with: "<root>"))"
    default:
      let text = String(decoding: try Data(contentsOf: URL(filePath: full)), as: UTF8.self)
      let digest = SHA256.hash(data: Data(text.replacing(root, with: "<root>").utf8))
      return "file " + digest.map { String(format: "%02x", $0) }.joined()
    }
  }

  private static let pluginInstalled = """
    bundle folder
    bundle/plugin folder
    bundle/plugin/package.json file 153be8e326bf6ae52db3de7697dcfb565eee2e70feb5772e94af94843417e751
    bundle/plugin/src folder
    bundle/plugin/src/index.ts file 450f0af4f4c1ecc4c7180f2e364c8a59bfed69dd350fb6b47bce8641c2a37786
    bundle/plugin/src/views folder
    bundle/plugin/src/views/view.ts file b75495122862821d5d10eda150eda834e22ac4a3e3bb8892b8ed260d0c6b05b2
    config folder
    config/opencode folder
    config/opencode/agents folder
    config/opencode/agents/reviewer.md file 52ee1cebbf85cbc8df52f964a868d0d0c978b00ad151212ca89d2dbb39c66c27
    config/opencode/cli.json file 873afd706ed9cb7ef52fe03b96a8c8f513da5a8bf25a542b21b08ef62f44e027
    config/opencode/opencode.jsonc file 0c0051adbe903fa0ad5d32bfb1ad3bbcd39c4727413778f16f3eb7d96e4aa418
    config/opencode/plugins folder
    config/opencode/plugins/sample-notes folder
    config/opencode/plugins/sample-notes/package.json file 0e64ed183e306020283a0d4c3bb025d18235680b327437d147cb23a11a86f728
    config/opencode/plugins/sample-notes/src folder
    config/opencode/plugins/sample-notes/src/index.ts file c25d8fc8d664ad741394041a8879acccdc113ed9238ef0a62e3974c56313a4a5
    config/opencode/plugins/tended-dev folder 700
    config/opencode/plugins/tended-dev/install.json file 790eabd046706ed4f85697784a40965a62aca9a1d956b8ba32a0462f08a3f957 600
    config/opencode/plugins/tended-dev/package.json file 153be8e326bf6ae52db3de7697dcfb565eee2e70feb5772e94af94843417e751 600
    config/opencode/plugins/tended-dev/src folder 700
    config/opencode/plugins/tended-dev/src/index.ts file 450f0af4f4c1ecc4c7180f2e364c8a59bfed69dd350fb6b47bce8641c2a37786 600
    config/opencode/plugins/tended-dev/src/views folder 700
    config/opencode/plugins/tended-dev/src/views/view.ts file b75495122862821d5d10eda150eda834e22ac4a3e3bb8892b8ed260d0c6b05b2 600
    home folder
    home/Library folder 700
    home/Library/Application Support folder 700
    home/Library/Application Support/Tended Dev folder 700
    home/Library/Application Support/Tended Dev/installer.lock file e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 600
    home/Library/Application Support/Tended Dev/staging folder 700
    """
  private static let bothInstalled = """
    bundle folder
    bundle/plugin folder
    bundle/plugin/package.json file 153be8e326bf6ae52db3de7697dcfb565eee2e70feb5772e94af94843417e751
    bundle/plugin/src folder
    bundle/plugin/src/index.ts file 450f0af4f4c1ecc4c7180f2e364c8a59bfed69dd350fb6b47bce8641c2a37786
    bundle/plugin/src/views folder
    bundle/plugin/src/views/view.ts file b75495122862821d5d10eda150eda834e22ac4a3e3bb8892b8ed260d0c6b05b2
    config folder
    config/opencode folder
    config/opencode/agents folder
    config/opencode/agents/reviewer.md file 52ee1cebbf85cbc8df52f964a868d0d0c978b00ad151212ca89d2dbb39c66c27
    config/opencode/cli.json file 873afd706ed9cb7ef52fe03b96a8c8f513da5a8bf25a542b21b08ef62f44e027
    config/opencode/opencode.jsonc file 0c0051adbe903fa0ad5d32bfb1ad3bbcd39c4727413778f16f3eb7d96e4aa418
    config/opencode/plugins folder
    config/opencode/plugins/sample-notes folder
    config/opencode/plugins/sample-notes/package.json file 0e64ed183e306020283a0d4c3bb025d18235680b327437d147cb23a11a86f728
    config/opencode/plugins/sample-notes/src folder
    config/opencode/plugins/sample-notes/src/index.ts file c25d8fc8d664ad741394041a8879acccdc113ed9238ef0a62e3974c56313a4a5
    config/opencode/plugins/tended-dev folder 700
    config/opencode/plugins/tended-dev/install.json file 790eabd046706ed4f85697784a40965a62aca9a1d956b8ba32a0462f08a3f957 600
    config/opencode/plugins/tended-dev/package.json file 153be8e326bf6ae52db3de7697dcfb565eee2e70feb5772e94af94843417e751 600
    config/opencode/plugins/tended-dev/src folder 700
    config/opencode/plugins/tended-dev/src/index.ts file 450f0af4f4c1ecc4c7180f2e364c8a59bfed69dd350fb6b47bce8641c2a37786 600
    config/opencode/plugins/tended-dev/src/views folder 700
    config/opencode/plugins/tended-dev/src/views/view.ts file b75495122862821d5d10eda150eda834e22ac4a3e3bb8892b8ed260d0c6b05b2 600
    config/opencode/skills folder 700
    config/opencode/skills/tended-dev folder 700
    config/opencode/skills/tended-dev/SKILL.md file 3f60de6d8f94eda49a858da1fa4cbd7e6225dd3a228311d68ecdcf162a8c8a88 600
    config/opencode/skills/tended-dev/install.json file de27d0f363a6d8489e15a393b7e9898350f68d7b8716a95a4b5899ae18cadccf 600
    home folder
    home/Library folder 700
    home/Library/Application Support folder 700
    home/Library/Application Support/Tended Dev folder 700
    home/Library/Application Support/Tended Dev/installer.lock file e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 600
    home/Library/Application Support/Tended Dev/staging folder 700
    """
  private static let pluginRemoved = """
    bundle folder
    bundle/plugin folder
    bundle/plugin/package.json file 153be8e326bf6ae52db3de7697dcfb565eee2e70feb5772e94af94843417e751
    bundle/plugin/src folder
    bundle/plugin/src/index.ts file 450f0af4f4c1ecc4c7180f2e364c8a59bfed69dd350fb6b47bce8641c2a37786
    bundle/plugin/src/views folder
    bundle/plugin/src/views/view.ts file b75495122862821d5d10eda150eda834e22ac4a3e3bb8892b8ed260d0c6b05b2
    config folder
    config/opencode folder
    config/opencode/agents folder
    config/opencode/agents/reviewer.md file 52ee1cebbf85cbc8df52f964a868d0d0c978b00ad151212ca89d2dbb39c66c27
    config/opencode/cli.json file 873afd706ed9cb7ef52fe03b96a8c8f513da5a8bf25a542b21b08ef62f44e027
    config/opencode/opencode.jsonc file 0c0051adbe903fa0ad5d32bfb1ad3bbcd39c4727413778f16f3eb7d96e4aa418
    config/opencode/plugins folder
    config/opencode/plugins/sample-notes folder
    config/opencode/plugins/sample-notes/package.json file 0e64ed183e306020283a0d4c3bb025d18235680b327437d147cb23a11a86f728
    config/opencode/plugins/sample-notes/src folder
    config/opencode/plugins/sample-notes/src/index.ts file c25d8fc8d664ad741394041a8879acccdc113ed9238ef0a62e3974c56313a4a5
    home folder
    home/Library folder 700
    home/Library/Application Support folder 700
    home/Library/Application Support/Tended Dev folder 700
    home/Library/Application Support/Tended Dev/installer.lock file e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 600
    home/Library/Application Support/Tended Dev/staging folder 700
    """
  private static let bothRemoved = """
    bundle folder
    bundle/plugin folder
    bundle/plugin/package.json file 153be8e326bf6ae52db3de7697dcfb565eee2e70feb5772e94af94843417e751
    bundle/plugin/src folder
    bundle/plugin/src/index.ts file 450f0af4f4c1ecc4c7180f2e364c8a59bfed69dd350fb6b47bce8641c2a37786
    bundle/plugin/src/views folder
    bundle/plugin/src/views/view.ts file b75495122862821d5d10eda150eda834e22ac4a3e3bb8892b8ed260d0c6b05b2
    config folder
    config/opencode folder
    config/opencode/agents folder
    config/opencode/agents/reviewer.md file 52ee1cebbf85cbc8df52f964a868d0d0c978b00ad151212ca89d2dbb39c66c27
    config/opencode/cli.json file 873afd706ed9cb7ef52fe03b96a8c8f513da5a8bf25a542b21b08ef62f44e027
    config/opencode/opencode.jsonc file 0c0051adbe903fa0ad5d32bfb1ad3bbcd39c4727413778f16f3eb7d96e4aa418
    config/opencode/plugins folder
    config/opencode/plugins/sample-notes folder
    config/opencode/plugins/sample-notes/package.json file 0e64ed183e306020283a0d4c3bb025d18235680b327437d147cb23a11a86f728
    config/opencode/plugins/sample-notes/src folder
    config/opencode/plugins/sample-notes/src/index.ts file c25d8fc8d664ad741394041a8879acccdc113ed9238ef0a62e3974c56313a4a5
    config/opencode/skills folder 700
    home folder
    home/Library folder 700
    home/Library/Application Support folder 700
    home/Library/Application Support/Tended Dev folder 700
    home/Library/Application Support/Tended Dev/installer.lock file e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 600
    home/Library/Application Support/Tended Dev/staging folder 700
    """
  private static let bothOverOutdated = """
    bundle folder
    bundle/plugin folder
    bundle/plugin/package.json file 153be8e326bf6ae52db3de7697dcfb565eee2e70feb5772e94af94843417e751
    bundle/plugin/src folder
    bundle/plugin/src/index.ts file 450f0af4f4c1ecc4c7180f2e364c8a59bfed69dd350fb6b47bce8641c2a37786
    bundle/plugin/src/views folder
    bundle/plugin/src/views/view.ts file b75495122862821d5d10eda150eda834e22ac4a3e3bb8892b8ed260d0c6b05b2
    config folder
    config/opencode folder
    config/opencode/agents folder
    config/opencode/agents/reviewer.md file 52ee1cebbf85cbc8df52f964a868d0d0c978b00ad151212ca89d2dbb39c66c27
    config/opencode/cli.json file 873afd706ed9cb7ef52fe03b96a8c8f513da5a8bf25a542b21b08ef62f44e027
    config/opencode/opencode.jsonc file 0c0051adbe903fa0ad5d32bfb1ad3bbcd39c4727413778f16f3eb7d96e4aa418
    config/opencode/plugins folder
    config/opencode/plugins/sample-notes folder
    config/opencode/plugins/sample-notes/package.json file 0e64ed183e306020283a0d4c3bb025d18235680b327437d147cb23a11a86f728
    config/opencode/plugins/sample-notes/src folder
    config/opencode/plugins/sample-notes/src/index.ts file c25d8fc8d664ad741394041a8879acccdc113ed9238ef0a62e3974c56313a4a5
    config/opencode/plugins/tended-dev folder 700
    config/opencode/plugins/tended-dev/install.json file 790eabd046706ed4f85697784a40965a62aca9a1d956b8ba32a0462f08a3f957 600
    config/opencode/plugins/tended-dev/package.json file 153be8e326bf6ae52db3de7697dcfb565eee2e70feb5772e94af94843417e751 600
    config/opencode/plugins/tended-dev/src folder 700
    config/opencode/plugins/tended-dev/src/index.ts file 450f0af4f4c1ecc4c7180f2e364c8a59bfed69dd350fb6b47bce8641c2a37786 600
    config/opencode/plugins/tended-dev/src/views folder 700
    config/opencode/plugins/tended-dev/src/views/view.ts file b75495122862821d5d10eda150eda834e22ac4a3e3bb8892b8ed260d0c6b05b2 600
    config/opencode/skills folder 700
    config/opencode/skills/tended-dev folder 700
    config/opencode/skills/tended-dev/SKILL.md file 3f60de6d8f94eda49a858da1fa4cbd7e6225dd3a228311d68ecdcf162a8c8a88 600
    config/opencode/skills/tended-dev/install.json file de27d0f363a6d8489e15a393b7e9898350f68d7b8716a95a4b5899ae18cadccf 600
    home folder
    home/Library folder 700
    home/Library/Application Support folder 700
    home/Library/Application Support/Tended Dev folder 700
    home/Library/Application Support/Tended Dev/installer.lock file e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 600
    home/Library/Application Support/Tended Dev/staging folder 700
    """
  private static let damagedSkillRemoved = """
    bundle folder
    bundle/plugin folder
    bundle/plugin/package.json file 153be8e326bf6ae52db3de7697dcfb565eee2e70feb5772e94af94843417e751
    bundle/plugin/src folder
    bundle/plugin/src/index.ts file 450f0af4f4c1ecc4c7180f2e364c8a59bfed69dd350fb6b47bce8641c2a37786
    bundle/plugin/src/views folder
    bundle/plugin/src/views/view.ts file b75495122862821d5d10eda150eda834e22ac4a3e3bb8892b8ed260d0c6b05b2
    config folder
    config/opencode folder
    config/opencode/agents folder
    config/opencode/agents/reviewer.md file 52ee1cebbf85cbc8df52f964a868d0d0c978b00ad151212ca89d2dbb39c66c27
    config/opencode/cli.json file 873afd706ed9cb7ef52fe03b96a8c8f513da5a8bf25a542b21b08ef62f44e027
    config/opencode/opencode.jsonc file 0c0051adbe903fa0ad5d32bfb1ad3bbcd39c4727413778f16f3eb7d96e4aa418
    config/opencode/plugins folder
    config/opencode/plugins/sample-notes folder
    config/opencode/plugins/sample-notes/package.json file 0e64ed183e306020283a0d4c3bb025d18235680b327437d147cb23a11a86f728
    config/opencode/plugins/sample-notes/src folder
    config/opencode/plugins/sample-notes/src/index.ts file c25d8fc8d664ad741394041a8879acccdc113ed9238ef0a62e3974c56313a4a5
    config/opencode/skills folder 700
    home folder
    home/Library folder 700
    home/Library/Application Support folder 700
    home/Library/Application Support/Tended Dev folder 700
    home/Library/Application Support/Tended Dev/installer.lock file e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 600
    home/Library/Application Support/Tended Dev/staging folder 700
    """
}
