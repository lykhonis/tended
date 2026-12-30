import Foundation
import Testing
import TrackerCore

@testable import TrackerConfig

/// What the guide says about the files, against the code that reads and writes them.
@Suite struct GuideTests {
  private let paths = SystemConfigFiles(folder: "/example", applicationSupport: "/support").paths
  private var guide: String { Config.guide(paths: paths, productName: "Example") }

  @Test func everyExampleIsReadWithoutAnIssue() {
    let examples = guide.components(separatedBy: "```yaml\n").dropFirst().map {
      $0.components(separatedBy: "\n```").first ?? ""
    }
    #expect(examples.count == 5)
    for example in examples { #expect(allIssues(read(example)) == [], "\(example)") }
  }

  @Test func itNamesTheFilesStatesAndStatusKeysOfTheCode() throws {
    let files = Set(ConfigFile.allCases.map(\.rawValue))
    let states = Set(ConfigFileState.allCases.map(\.rawValue))
    let paths = Set([paths.config, paths.schema, paths.status, paths.guide])
    #expect(paths == Set(files.map { "/example/\($0)" }))
    let others: Set = ["true", "false", "name", "archived", #"\u200B"#, "~1", "/", "~0", "~"]

    // The rules and the keys that follow are about `config.yaml` alone.
    let text = try #require(guide.components(separatedBy: "\n## Rules\n").first)
    let named = Set(
      text.replacing(/```.*?```/.dotMatchesNewlines(), with: "").matches(of: /`([^`]+)`/).map { String($0.1) })
    #expect(
      named.subtracting(files).subtracting(paths).subtracting(states).subtracting(others).isSubset(of: try statusKeys))
    #expect(named.isSuperset(of: paths.union(states)))
  }

  /// Of a status that has every value.
  private var statusKeys: Set<String> {
    get throws {
      let change = ConfigChange(path: "/a", before: "1", after: "2")
      let issue = ConfigIssue(code: .unknownKey, path: "/a", mark: mark(1, 1), detail: "A sentence.")
      let status = ConfigStatus(
        state: .conflict, fileSHA256: "0", fileInForce: false, isFileLinked: false, version: 1, appliesFrom: today,
        changes: [change], issues: [issue], conflict: [change])
      return keys(of: try tree(YAMLConfigCodec.read(status.text(writtenAt: 0))))
    }
  }

  private func keys(of tree: ConfigTree) -> Set<String> {
    switch tree {
    case .scalar: []
    case .list(let items, _): items.reduce(into: []) { $0.formUnion(keys(of: $1)) }
    case .map(let entries, _):
      entries.reduce(into: []) { $0.formUnion(keys(of: $1.value).union([$1.key])) }
    }
  }
}
