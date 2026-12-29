import Foundation
import TrackerCore

extension OwnedFolder {
  /// The folder of the plugin. `bundledPlugin` is the folder of the plugin the app carries.
  static func plugin(_ bundledPlugin: String, paths: AppPaths, files: any SetupFiles) throws -> OwnedFolder {
    struct Manifest: Decodable { let name: String }
    let plugin = try BundledPlugin(folder: bundledPlugin, files: files)
    return OwnedFolder(
      parent: "plugins", name: paths.pluginFolderName, version: plugin.version,
      content: plugin.entries.map(\.path) + [InstallFile.name],
      build: { try plugin.build(at: $0, spoolDirectory: paths.spool, files: files) },
      signs: { folder in
        func read<Sign: Decodable>(_ type: Sign.Type, _ name: String) -> Sign? {
          try? JSONDecoder().decode(type, from: files.read("\(folder)/\(name)"))
        }
        return Signs(
          installedVersion: read(InstallFile.self, InstallFile.name)?.version,
          isNamedAsOurs: read(Manifest.self, BundledPlugin.manifestName)?.name == plugin.name)
      })
  }
}
