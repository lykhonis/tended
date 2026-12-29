/// A folder of ours in the configuration folder of opencode: its place, its content, and how it is known as ours.
struct OwnedFolder {
  /// What a folder says about whose it is. A sign that cannot be read is no sign.
  struct Signs {
    /// The version in a valid install file.
    let installedVersion: String?
    let isNamedAsOurs: Bool
  }

  /// The folder it goes into, relative to the configuration folder. It can be missing there.
  let parent: String
  let name: String
  /// The version the app carries.
  let version: String
  /// Every folder and file in it, relative to it.
  let content: [String]
  /// Makes a complete one at a path where nothing is. It outlasts a loss of power when this returns.
  let build: (_ target: String) throws -> Void
  /// Reads the signs of an existing folder.
  let signs: (_ folder: String) -> Signs
}
