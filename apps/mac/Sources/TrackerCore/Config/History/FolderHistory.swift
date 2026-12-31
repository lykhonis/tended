/// The rule that decides for a folder on one day.
public struct FolderRule: Sendable, Equatable {
  /// The path the rule was written for, not the folder that was asked about.
  public let path: String
  /// `.unassigned` for a folder that clients share.
  public let target: Target

  public init(path: String, target: Target) {
    self.path = path
    self.target = target
  }
}

/// The folder rules over all days.
struct FolderHistory: Sendable {
  /// The rules of one folder, whatever letter case each version writes it in.
  private struct Folder {
    /// The names as they are compared.
    let keys: [String]
    let rule: DatedValue<FolderRule?>
  }

  /// The longest path first.
  private let folders: [Folder]

  init(versions: [FromDay<ConfigDocument>]) {
    let targets = versions.map { FromDay(startDay: $0.startDay, value: Self.targets(of: $0.value)) }
    let paths = Set(targets.flatMap(\.value.keys)).sorted()
    folders = Dictionary(grouping: paths, by: Self.keys(of:)).map { keys, spellings in
      let rules = targets.map { version in
        FromDay(
          startDay: version.startDay,
          value: spellings.lazy.compactMap { path in
            version.value[path].map { FolderRule(path: path, target: $0) }
          }.first)
      }
      return Folder(keys: keys, rule: DatedValue(defaultValue: nil, versions: rules))
    }
    .sorted { $0.keys.count > $1.keys.count }
  }

  /// The longest path that contains the folder and has a rule on that day decides. A folder longer than a path may be
  /// has none.
  func rule(folder: String, on day: LocalDay) -> FolderRule? {
    guard case .path(let maximumLength) = ConfigFields.folderPath, !folder.isLonger(than: maximumLength) else {
      return nil
    }
    let keys = Self.keys(of: folder)
    return folders.lazy.filter { keys.starts(with: $0.keys) }.compactMap { $0.rule.value(on: day) }.first
  }

  private static func keys(of path: String) -> [String] {
    FolderPath.names(in: path).map(FolderPath.key)
  }

  private static func targets(of document: ConfigDocument) -> [String: Target] {
    var targets: [String: Target] = [:]
    for client in document.clients {
      for folder in client.folders {
        targets[folder.path] = .client(clientID: client.id, projectID: folder.projectID)
      }
    }
    for path in document.ignoredFolders {
      targets[path] = .ignored
    }
    for folder in document.sharedFolders {
      targets[folder.path] = .unassigned
    }
    return targets
  }
}
