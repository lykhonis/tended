/// What is in the place of a folder of ours.
enum InstalledFolder: Equatable {
  case absent
  /// It has neither sign of ours, or it is no folder. The app never changes it.
  case foreign
  /// It has one of the two signs of ours: a valid install file, and our name.
  case damaged
  case whole(isCurrent: Bool)

  init(at path: String, as owned: OwnedFolder, files: any SetupFiles) throws {
    switch try files.kind(of: path) {
    case nil: self = .absent
    case .file, .other: self = .foreign
    case .folder:
      let signs = owned.signs(path)
      switch (signs.hasInstallFile, signs.isNamedAsOurs) {
      case (true, true): self = .whole(isCurrent: signs.isCurrent)
      case (false, false): self = .foreign
      default: self = .damaged
      }
    }
  }
}
