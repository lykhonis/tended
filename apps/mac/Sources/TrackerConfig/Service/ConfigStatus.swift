import Foundation
import TrackerCore

/// What `status.yaml` says, apart from the time at which it was written.
struct ConfigStatus: Equatable {
  let state: ConfigFileState
  let fileSHA256: String?
  /// Whether the file holds the text in force.
  var fileInForce: Bool
  let isFileLinked: Bool
  /// The version in force.
  let version: Int?
  /// From when the changes apply.
  let appliesFrom: LocalDay?
  /// What the last version that changed a value changed.
  let changes: [ConfigChange]
  let issues: [ConfigIssue]
  let conflict: [ConfigChange]

  func text(checkedAt: Int64) -> Data {
    let checkedAt = Date(timeIntervalSince1970: TimeInterval(checkedAt / 1_000)).formatted(.iso8601)
    let entries: [(String, ConfigTree?)] = [
      ("state", .scalar(state.rawValue, quoted: false, nil)),
      ("checkedAt", .text(checkedAt)),
      ("fileSHA256", fileSHA256.map { .text($0) }),
      ("fileInForce", .scalar(String(fileInForce), quoted: false, nil)),
      ("version", version.map { .number($0) }),
      ("appliesFrom", appliesFrom.map { .text($0) }),
      ("changes", .list(changes.map(Self.tree), nil)),
      ("issues", .list(issues.map(tree), nil)),
      ("conflict", .list(conflict.map(Self.tree), nil)),
    ]
    let firstLine = "# Written by the app. An edit of this file has no effect."
    return Data(YAMLConfigCodec.write(.map(entries), firstLine: firstLine).utf8)
  }

  private static func tree(_ change: ConfigChange) -> ConfigTree {
    .map([
      ("path", .text(VisibleText.shown(change.path))),
      ("before", change.before.map { .text(VisibleText.shown($0)) } ?? .null),
      ("after", change.after.map { .text(VisibleText.shown($0)) } ?? .null),
    ])
  }

  private func tree(_ issue: ConfigIssue) -> ConfigTree {
    .map([
      ("code", .text(issue.code.rawValue)),
      ("line", issue.mark.map { .number($0.line) }),
      ("column", issue.mark.map { .number($0.column) }),
      // The path of an issue has its backslashes doubled already. A linked file can be of another program: its keys and
      // values are in the path, and an agent that reads the status sends them away.
      ("path", isFileLinked ? nil : .text(VisibleText.withCodes(issue.path))),
      ("detail", .text(VisibleText.withCodes(issue.detail))),
    ])
  }
}

extension ConfigTree {
  /// The entries that have a value.
  fileprivate static func map(_ entries: [(String, ConfigTree?)]) -> ConfigTree {
    .map(entries.compactMap { key, value in value.map { ConfigTreeEntry(key: key, keyMark: nil, value: $0) } }, nil)
  }

  fileprivate static func text(_ text: String) -> ConfigTree { .scalar(text, quoted: true, nil) }
  fileprivate static func number(_ number: Int) -> ConfigTree { .scalar(String(number), quoted: false, nil) }
  fileprivate static let null = ConfigTree.scalar("null", quoted: false, nil)
}
