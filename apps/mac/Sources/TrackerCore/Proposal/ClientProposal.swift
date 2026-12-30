/// A client that the folders of past sessions suggest.
public struct ProposedClient: Sendable, Equatable, Codable {
  /// The last part of the folder, cut after a whole character to the length that a client's name may have. No two are
  /// equal: a number at its end tells a cut one from another. Empty when no whole character fits.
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
    let whole = Dictionary(grouping: folders.filter { $0.keys.count > depth }, by: { $0.keys[depth] }).values
      .compactMap { group in
        group.first.map { first in
          ProposedClient(
            name: first.parts[depth],
            folder: first.parts.prefix(depth + 1).joined(separator: "/"),
            sessionCount: group.reduce(0) { $0 + $1.sessionCount })
        }
      }
      .sorted { isBefore($0.folder, $1.folder) }
    return zip(whole, clientNames(whole.map(\.name)))
      .map { ProposedClient(name: $1, folder: $0.folder, sessionCount: $0.sessionCount) }
      .sorted {
        $0.sessionCount == $1.sessionCount ? isBefore($0.folder, $1.folder) : $0.sessionCount > $1.sessionCount
      }
  }

  /// Every name within the length of a client's. One that fits is kept, and one that is cut never equals another.
  private static func clientNames(_ names: [String]) -> [String] {
    let limit = ConfigFields.nameLength.upperBound
    var taken = Set(names.filter { !$0.isLonger(than: limit) })
    return names.map { name in
      guard name.isLonger(than: limit) else { return name }
      let free = Config.firstFree(taken: taken, separator: " ") { ending in
        let cut = name.shortened(to: limit - ending.count)
        return cut.isEmpty ? "" : cut + ending
      }
      // An empty name is for the owner to fill in, so it is never taken.
      if !free.isEmpty { taken.insert(free) }
      return free
    }
  }

  /// Each folder that a rule could name once, in a fixed order. Sessions are counted by the bytes of their folder, and
  /// only what is left is folded and compared as text.
  private static func counted(_ paths: [String]) -> [Folder] {
    Dictionary(grouping: paths, by: { Array($0.utf8) }).values
      .compactMap { same in
        guard let path = same.first, ConfigFields.folderPath.problem(with: .scalar(path, quoted: true, nil)) == nil
        else { return nil }
        let parts = FolderPath.names(in: path)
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
}
