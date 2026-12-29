import Foundation

/// What is in the place of the plugin's folder.
enum InstalledFolder: Equatable {
  case absent
  /// It has neither sign of ours, or it is no folder. The app never changes it.
  case foreign
  /// It has one of the two signs of ours: a valid install file, and a manifest with the plugin's name.
  case damaged
  case whole(version: String)

  init(at path: String, pluginName: String, files: any SetupFiles) throws {
    struct Manifest: Decodable { let name: String }
    switch try files.kind(of: path) {
    case nil: self = .absent
    case .file, .other: self = .foreign
    case .folder:
      // A sign that cannot be read is no sign.
      func read<Sign: Decodable>(_ type: Sign.Type, _ name: String) -> Sign? {
        try? JSONDecoder().decode(type, from: files.read("\(path)/\(name)"))
      }
      let install = read(InstallFile.self, InstallFile.name)
      let isNamedAsOurs = read(Manifest.self, BundledPlugin.manifestName)?.name == pluginName
      switch (install, isNamedAsOurs) {
      case (let install?, true): self = .whole(version: install.version)
      case (nil, false): self = .foreign
      default: self = .damaged
      }
    }
  }
}
