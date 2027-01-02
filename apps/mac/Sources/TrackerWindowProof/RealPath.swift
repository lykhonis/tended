import Foundation

enum RealPath {
  static func of(_ path: String) -> String? {
    guard path.hasPrefix("/"), !path.contains("\0") else { return nil }
    var existing = path
    var missing: [String] = []
    while true {
      if let real = realpath(existing, nil) {
        defer { free(real) }
        let start = String(cString: real)
        return missing.isEmpty ? start : ([start == "/" ? "" : start] + missing.reversed()).joined(separator: "/")
      }
      var status = stat()
      guard lstat(existing, &status) != 0, errno == ENOENT, let slash = existing.lastIndex(of: "/") else { return nil }
      let name = String(existing[existing.index(after: slash)...])
      guard name != ".." else { return nil }
      if !name.isEmpty, name != "." { missing.append(name) }
      existing = slash == existing.startIndex ? "/" : String(existing[..<slash])
    }
  }

  static func isBelow(_ path: String, _ folder: String) -> Bool {
    guard let path = of(path), let folder = of(folder) else { return false }
    return path.hasPrefix(folder == "/" ? "/" : "\(folder)/") && path != folder
  }
}
