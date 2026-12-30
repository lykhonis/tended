import Foundation
import TrackerCore

extension OwnedFolder {
  /// The folder of the plugin in the configuration folder `config`.
  static func plugin(
    _ plugin: BundledPlugin, in config: String, paths: AppPaths, files: any SetupFiles
  ) -> OwnedFolder {
    struct Manifest: Decodable { let name: String }
    return OwnedFolder(
      parent: "\(config)/plugins", name: paths.pluginFolderName, unjudgedName: "unjudged",
      content: plugin.entries.map(\.path) + [InstallFile.name],
      build: { try plugin.build(at: $0, spoolDirectory: paths.spool, files: files) },
      signs: { folder in
        let install = files.readJSON(InstallFile.self, "\(folder)/\(InstallFile.name)")
        let manifest = files.readJSON(Manifest.self, "\(folder)/\(BundledPlugin.manifestName)")
        return Signs(
          hasInstallFile: install != nil, isNamedAsOurs: manifest?.name == plugin.name,
          isCurrent: install == plugin.installFile(spoolDirectory: paths.spool)
            && (try? plugin.content(files: files)).map { files.holds($0, in: folder) } ?? false)
      })
  }
}
