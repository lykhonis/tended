/// A client that the folders of past sessions suggest.
public struct ProposedClient: Sendable, Equatable, Codable {
  /// The last part of the folder.
  public let name: String
  public let folder: String
  /// The sessions in the folder and below it.
  public let sessionCount: Int

  public init(name: String, folder: String, sessionCount: Int) {
    self.name = name
    self.folder = folder
    self.sessionCount = sessionCount
  }
}

public enum ClientProposal {
  private struct Folder {
    let path: String
    let parts: [String]
    /// The parts as they are compared.
    let keys: [String]
    let sessionCount: Int
  }

  /// One client per top-level folder under the common parent of the folders, the one with most sessions first.
  /// `folders` has one entry per session. A session in the common parent itself belongs to none of them and is left
  /// out, as is a folder that no folder rule could name.
  public static func propose(folders: [String]) -> [ProposedClient] {
    let folders = counted(folders)
    let depth = parentDepth(of: folders.map(\.keys))
    return Dictionary(grouping: folders.filter { $0.keys.count > depth }, by: { $0.keys[depth] }).values
      .compactMap { group in
        group.first.map { first in
          ProposedClient(
            name: first.parts[depth], folder: first.parts.prefix(depth + 1).joined(separator: "/"),
            sessionCount: group.reduce(0) { $0 + $1.sessionCount })
        }
      }
      .sorted {
        $0.sessionCount == $1.sessionCount ? isBefore($0.folder, $1.folder) : $0.sessionCount > $1.sessionCount
      }
  }

  /// Each folder that a rule could name once, in a fixed order. Sessions are counted by the bytes of their folder, and
  /// only what is left is folded and compared as text.
  private static func counted(_ paths: [String]) -> [Folder] {
    Dictionary(grouping: paths, by: { Array($0.utf8) }).values
      .compactMap { same in
        guard let path = same.first, ConfigFields.folderPath.problem(with: .scalar(path, quoted: true, nil)) == nil
        else { return nil }
        let parts = parts(of: path)
        return Folder(path: path, parts: parts, keys: parts.map(FolderPath.key), sessionCount: same.count)
      }
      .sorted { isBefore($0.path, $1.path) }
  }

  /// By bytes, which takes no more time for one text than for another.
  private static func isBefore(_ left: String, _ right: String) -> Bool {
    left.utf8.lexicographicallyPrecedes(right.utf8)
  }

  /// How many parts the common parent has. When everything lies in one folder, that folder is the client, and the one
  /// above it the common parent.
  private static func parentDepth(of paths: [[String]]) -> Int {
    guard let first = paths.first else { return 0 }
    let shared = paths.dropFirst().reduce(first.count) { shared, path in
      zip(first.prefix(shared), path).prefix { $0 == $1 }.count
    }
    let below = Set(paths.compactMap { $0.dropFirst(shared).first })
    return below.count > 1 ? shared : shared - 1
  }

  /// Split by Unicode scalar, because a slash and a combining mark after it are one `Character`.
  private static func parts(of path: String) -> [String] {
    path.unicodeScalars.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
  }
}
