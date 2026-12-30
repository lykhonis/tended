import Foundation
import TrackerCore

/// Marks a folder as the skill of the app.
struct SkillInstallFile: Codable {
  let skill: String
}

extension OwnedFolder {
  /// The folder of the skill in the configuration folder `config`. Whose a folder is does not depend on the body.
  static func skill(
    _ skill: SkillText, in config: String, paths: AppPaths, files: any SetupFiles
  ) -> OwnedFolder {
    let identifier = paths.pluginFolderName
    let content = Data(skill.text.utf8)
    return OwnedFolder(
      parent: "\(config)/skills", name: identifier, unjudgedName: "unjudged-skill",
      content: [SkillText.fileName, InstallFile.name],
      build: { target in
        try files.createFolder(target)
        try files.createLasting("\(target)/\(SkillText.fileName)", content)
        try files.createLastingJSON("\(target)/\(InstallFile.name)", SkillInstallFile(skill: identifier))
        try files.writeThrough(target)
      },
      signs: { folder in
        let install = files.readJSON(SkillInstallFile.self, "\(folder)/\(InstallFile.name)")
        let found = try? files.read("\(folder)/\(SkillText.fileName)")
        return Signs(
          hasInstallFile: install?.skill == identifier,
          isNamedAsOurs: found.flatMap { String(data: $0, encoding: .utf8) }.map(skill.isNamed) ?? false,
          isCurrent: files.holds([SkillText.fileName: content], in: folder))
      })
  }
}
