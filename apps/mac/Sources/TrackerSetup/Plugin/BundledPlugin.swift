import Foundation

/// The plugin as the app carries it.
struct BundledPlugin {
  struct Entry {
    /// Relative to the plugin's folder.
    let path: String
    let kind: EntryKind
  }

  static let manifestName = "package.json"

  let folder: String
  let name: String
  let version: String
  /// Each folder comes before what it holds. All are files and folders.
  let entries: [Entry]

  init(folder: String, files: any SetupFiles) throws {
    struct Manifest: Decodable { let name, version: String }
    let manifest = try JSONDecoder().decode(Manifest.self, from: files.read("\(folder)/\(Self.manifestName)"))
    self.folder = folder
    name = manifest.name
    version = manifest.version
    entries = try files.contents(of: folder).map { path in
      let full = "\(folder)/\(path)"
      guard let kind = try files.kind(of: full), kind != .other else {
        throw InstallError.unsupportedEntry(path: full)
      }
      return Entry(path: path, kind: kind)
    }
  }

  func installFile(spoolDirectory: String) -> InstallFile {
    InstallFile(spoolDirectory: spoolDirectory, version: version)
  }

  /// What is in each file, by its path relative to the folder.
  func content(files: any SetupFiles) throws -> [String: Data] {
    try entries.reduce(into: [:]) { content, entry in
      if entry.kind == .file { content[entry.path] = try files.read("\(folder)/\(entry.path)") }
    }
  }

  /// Makes a complete copy with its install file, which outlasts a loss of power when this returns.
  func build(at target: String, spoolDirectory: String, files: any SetupFiles) throws {
    var folders = [target]
    try files.createFolder(target)
    for entry in entries {
      let path = "\(target)/\(entry.path)"
      if entry.kind == .folder {
        try files.createFolder(path)
        folders.append(path)
      } else {
        try files.createLasting(path, files.read("\(folder)/\(entry.path)"))
      }
    }
    try files.createLastingJSON("\(target)/\(InstallFile.name)", installFile(spoolDirectory: spoolDirectory))
    for folder in folders { try files.writeThrough(folder) }
  }
}
