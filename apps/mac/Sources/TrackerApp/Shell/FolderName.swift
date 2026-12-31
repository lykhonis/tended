import Foundation

enum FolderName {
  static func last(of path: String) -> String { URL(filePath: path).lastPathComponent }

  static func shortest(for paths: Set<String>) -> [String: String] { shortest(for: Array(paths), parts: 1) }

  private static func shortest(for paths: [String], parts: Int) -> [String: String] {
    Dictionary(grouping: paths, by: { last(parts, of: $0) }).reduce(into: [:]) { names, alike in
      let canDiffer = alike.value.count > 1 && alike.value.contains { last(parts + 1, of: $0) != alike.key }
      let found =
        canDiffer
        ? shortest(for: alike.value, parts: parts + 1)
        : Dictionary(uniqueKeysWithValues: alike.value.map { ($0, alike.key) })
      names.merge(found) { $1 }
    }
  }

  private static func last(_ parts: Int, of path: String) -> String {
    let folders = URL(filePath: path).pathComponents.filter { $0 != "/" }
    return folders.isEmpty ? last(of: path) : folders.suffix(parts).joined(separator: "/")
  }
}
