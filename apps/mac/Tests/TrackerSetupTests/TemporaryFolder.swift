import CryptoKit
import Foundation
import TrackerSetup

/// A folder of its own below the temporary folder, removed with this value. Its path goes through no symbolic link.
final class TemporaryFolder: Sendable {
  let path: String
  private let isOwned: Bool

  init() throws {
    isOwned = true
    let folder = FileManager.default.temporaryDirectory.appending(path: "tracker-setup-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    path = try Self.resolved(folder.path(percentEncoded: false))
  }

  /// The folder of another process, which removes it.
  init(of path: String) {
    self.path = path
    isOwned = false
  }

  deinit {
    if isOwned { try? SystemSetupFiles().remove(path) }
  }

  static func resolved(_ path: String) throws -> String {
    guard let resolved = realpath(path, nil) else { throw CocoaError(.fileNoSuchFile) }
    defer { free(resolved) }
    return String(cString: resolved)
  }
}

/// What a folder holds: the hash of every file, the target of every link, and the permissions of every entry.
struct Snapshot: Equatable {
  struct Entry: Equatable {
    let content: String
    let permissions: Int
  }

  let entries: [String: Entry]

  init(_ folder: String) throws {
    let files = FileManager.default
    entries = try files.subpathsOfDirectory(atPath: folder).reduce(into: [:]) { entries, name in
      let path = "\(folder)/\(name)"
      let attributes = try files.attributesOfItem(atPath: path)
      let content =
        switch attributes[.type] as? FileAttributeType {
        case .typeDirectory: "folder"
        case .typeSymbolicLink: "link to \(try files.destinationOfSymbolicLink(atPath: path))"
        default: SHA256.hash(data: try Data(contentsOf: URL(filePath: path))).description
        }
      entries[name] = Entry(content: content, permissions: attributes[.posixPermissions] as? Int ?? -1)
    }
  }

  private init(entries: [String: Entry]) {
    self.entries = entries
  }

  static let empty = Snapshot(entries: [:])

  var names: Set<String> { Set(entries.keys) }

  func leavingOut(_ folder: String) -> Snapshot {
    Snapshot(entries: entries.filter { $0.key != folder && !$0.key.hasPrefix("\(folder)/") })
  }

  func only(_ folder: String) -> Snapshot {
    Snapshot(
      entries: entries.reduce(into: [:]) { found, entry in
        if entry.key.hasPrefix("\(folder)/") { found[String(entry.key.dropFirst(folder.count + 1))] = entry.value }
      })
  }
}
