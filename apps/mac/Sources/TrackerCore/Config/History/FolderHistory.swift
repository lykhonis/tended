/// The folder rules over all days.
struct FolderHistory: Sendable {
  private struct Rule {
    let names: [String]
    let target: DatedValue<Target>
  }

  private let rules: [Rule]

  init(versions: [FromDay<ConfigDocument>]) {
    let targets = versions.map { FromDay(startDay: $0.startDay, value: Self.targets(of: $0.value)) }
    rules = Set(targets.flatMap(\.value.keys)).map { path in
      Rule(
        names: Self.names(in: path),
        target: DatedValue(
          defaultValue: .unassigned,
          versions: targets.map { FromDay(startDay: $0.startDay, value: $0.value[path] ?? .unassigned) }))
    }
  }

  /// The longest path that contains the folder and has a rule on that day decides.
  func target(folder: String, on day: LocalDay) -> Target {
    let names = Self.names(in: folder)
    let containing = rules.filter { names.starts(with: $0.names) && $0.target.value(on: day) != .unassigned }
    return containing.max { $0.names.count < $1.names.count }?.target.value(on: day) ?? .unassigned
  }

  /// Split by Unicode scalar, because a slash and a combining mark after it are one `Character`. Names are compared as
  /// texts, so the composed and the decomposed form of a letter are equal.
  private static func names(in path: String) -> [String] {
    path.unicodeScalars.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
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
    return targets
  }
}
