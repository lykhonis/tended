/// A folder of ours in the configuration folder of opencode: its place, its content, and how it is known as ours.
struct OwnedFolder {
  /// What a folder says about whose it is. A sign that cannot be read is no sign.
  struct Signs {
    let hasInstallFile: Bool
    let isNamedAsOurs: Bool
    /// Whether it is the one the app would install now. It counts only with both signs.
    let isCurrent: Bool
  }

  /// The folder it goes into. It can be missing.
  let parent: String
  let name: String
  /// Its name in the staging folder from when it is taken away until it is known whose it is.
  let unjudgedName: String
  /// Every folder and file in it, relative to it.
  let content: [String]
  /// Makes a complete one at a path where nothing is. It outlasts a loss of power when this returns.
  let build: (_ target: String) throws -> Void
  /// Reads the signs of an existing folder.
  let signs: (_ folder: String) -> Signs

  var path: String { "\(parent)/\(name)" }
}
