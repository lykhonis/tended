extension Config {
  /// What differs between two documents, as the file would write it. A side that has no such client, project or folder
  /// has no value; a value that is only its default there is no change. The order of a list is no change either.
  public static func changes(from old: ConfigDocument, to new: ConfigDocument) -> [ConfigChange] {
    let settings = changes(
      ConfigFields.Settings.all, at: [ConfigFields.settings.name], from: old.settings, to: new.settings)
    let clients = pairs(old.clients, new.clients, by: \.id).flatMap { changes(of: $0) }
    let ignored = changes(
      ofItemsAt: [ConfigFields.ignoredFolders.name], from: old.ignoredFolders, to: new.ignoredFolders)
    let shared = pairs(old.sharedFolders, new.sharedFolders, by: \.path).flatMap { folder in
      changes(
        ConfigFields.SharedFolder.all, at: [ConfigFields.sharedFolders.name, folder.id], from: folder.old,
        to: folder.new)
    }
    return settings + clients + ignored + shared
  }

  /// A place in the file as a JSON Pointer, in which an item of a list is named by its identifier or its path.
  static func path(_ parts: [String]) -> String {
    parts.map { "/" + escaped($0) }.joined()
  }

  public static func pathParts(_ path: String) -> [String] {
    path.unicodeScalars.split(separator: "/", omittingEmptySubsequences: false).dropFirst().map { part in
      var unescaped = String.UnicodeScalarView()
      var scalars = part.makeIterator()
      while let scalar = scalars.next() {
        guard scalar == "~" else {
          unescaped.append(scalar)
          continue
        }
        switch scalars.next() {
        case "1": unescaped.append("/")
        case "0": unescaped.append("~")
        case let other?: unescaped.append(contentsOf: [scalar, other])
        case nil: unescaped.append(scalar)
        }
      }
      return String(unescaped)
    }
  }

  /// By Unicode scalar, because a slash and a combining mark after it are one `Character`.
  private static func escaped(_ part: String) -> String {
    part.unicodeScalars.reduce(into: "") { escaped, scalar in
      switch scalar {
      case "~": escaped += "~0"
      case "/": escaped += "~1"
      default: escaped.unicodeScalars.append(scalar)
      }
    }
  }

  private struct Pair<Item> {
    let id: String
    let old: Item?
    let new: Item?
  }

  private static func changes(of client: Pair<ConfigClient>) -> [ConfigChange] {
    let place = [ConfigFields.clients.name, client.id]
    let labels = [ConfigFields.Client.name, ConfigFields.Client.archived.field]
    let projects = pairs(client.old?.projects ?? [], client.new?.projects ?? [], by: \.id).flatMap { project in
      changes(
        [ConfigFields.Project.name, ConfigFields.Project.archived.field],
        at: place + [ConfigFields.Client.projects.name, project.id], from: project.old, to: project.new)
    }
    let folders = pairs(client.old?.folders ?? [], client.new?.folders ?? [], by: \.path).flatMap { folder in
      changes(
        ConfigFields.Folder.all, at: place + [ConfigFields.Client.folders.name, folder.id], from: folder.old,
        to: folder.new)
    }
    return changes(labels, at: place, from: client.old, to: client.new)
      + changes(ConfigFields.Terms.all, at: place, from: client.old?.terms, to: client.new?.terms)
      + projects + folders
  }

  private static func changes(
    ofItemsAt place: [String], from old: [String], to new: [String]
  ) -> [ConfigChange] {
    pairs(old, new, by: \.self).compactMap { change(at: place + [$0.id], from: $0.old, to: $0.new) }
  }

  private static func change(at place: [String], from before: String?, to after: String?) -> ConfigChange? {
    before == after ? nil : ConfigChange(path: path(place), before: before, after: after)
  }

  private static func changes<Owner>(
    _ fields: [ConfigField<Owner>], at place: [String], from old: Owner?, to new: Owner?
  ) -> [ConfigChange] {
    fields.compactMap { field in
      let before = old.flatMap(field.text)
      let after = new.flatMap(field.text)
      guard before ?? field.key.defaultText != after ?? field.key.defaultText else { return nil }
      return ConfigChange(path: path(place + [field.key.name]), before: before, after: after)
    }
  }

  /// The items of both lists by identifier: those of the new list in its order, then those that are gone.
  private static func pairs<Item>(_ old: [Item], _ new: [Item], by id: (Item) -> String) -> [Pair<Item>] {
    let oldByID = Dictionary(old.map { (id($0), $0) }, uniquingKeysWith: { $1 })
    let newByID = Dictionary(new.map { (id($0), $0) }, uniquingKeysWith: { $1 })
    var seen: Set<String> = []
    return (new + old).map(id).filter { seen.insert($0).inserted }
      .map { Pair(id: $0, old: oldByID[$0], new: newByID[$0]) }
  }
}
