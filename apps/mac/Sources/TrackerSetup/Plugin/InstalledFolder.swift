/// What is in the place of a folder of ours.
enum InstalledFolder: Equatable {
  case absent
  /// It has neither sign of ours, or it is no folder. The app never changes it.
  case foreign
  /// It has one of the two signs of ours: a valid install file, and our name.
  case damaged
  case whole(version: String)

  init(at path: String, as owned: OwnedFolder, files: any SetupFiles) throws {
    switch try files.kind(of: path) {
    case nil: self = .absent
    case .file, .other: self = .foreign
    case .folder:
      let signs = owned.signs(path)
      switch (signs.installedVersion, signs.isNamedAsOurs) {
      case (let version?, true): self = .whole(version: version)
      case (nil, false): self = .foreign
      default: self = .damaged
      }
    }
  }
}
