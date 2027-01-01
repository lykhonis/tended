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
    let ignoredSites = changes(
      ofItemsAt: [ConfigFields.ignoredSites.name], from: old.ignoredSites.map(\.text), to: new.ignoredSites.map(\.text))
    let ignoredApps = changes(
      ofItemsAt: [ConfigFields.ignoredApps.name], from: old.ignoredApps, to: new.ignoredApps)
    return settings + clients + ignored + shared + ignoredSites + ignoredApps
      + changes(from: old.capture, to: new.capture)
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
      + projects + folders + changesOfRules(of: client, at: place)
  }

  private static func changesOfRules(of client: Pair<ConfigClient>, at place: [String]) -> [ConfigChange] {
    let sites = pairs(client.old?.sites ?? [], client.new?.sites ?? [], by: \.site.text).flatMap { site in
      let place = place + [ConfigFields.Client.sites.name, site.id]
      return changes(ConfigFields.Site.pattern, at: place, from: site.old?.site, to: site.new?.site)
        + changes([ConfigFields.Site.project.field], at: place, from: site.old, to: site.new)
    }
    let apps = pairs(client.old?.apps ?? [], client.new?.apps ?? [], by: \.bundleID).flatMap { app in
      changes(
        ConfigFields.App.all, at: place + [ConfigFields.Client.apps.name, app.id], from: app.old, to: app.new)
    }
    return sites + apps
  }

  private static func changes(from old: CaptureSettings, to new: CaptureSettings) -> [ConfigChange] {
    let place = [ConfigFields.capture.name]
    return changes(ConfigFields.Capture.switches, at: place, from: old, to: new)
      + changes(
        ofItemsAt: place + [ConfigFields.Capture.excludedApps.name], from: old.excludedApps, to: new.excludedApps)
      + changes(
        ofItemsAt: place + [ConfigFields.Capture.excludedSites.name], from: old.excludedSites, to: new.excludedSites)
  }

  private static func changes(
    ofItemsAt place: [String], from old: [String], to new: [String]
  ) -> [ConfigChange] {
    pairs(old, new, by: \.self).filter { $0.old != $0.new }
      .map { ConfigChange(path: path(place + [$0.id]), before: $0.old, after: $0.new) }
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

extension ConfigChange {
  /// The source that is switched on, or the exclusion that goes; nil when the change widens nothing.
  public var captureWidening: CaptureWideningKind? {
    let parts = Config.pathParts(path)
    guard parts.first == ConfigFields.capture.name, parts.count > 1 else { return nil }
    let isSwitchedOn = after == true.configText
    let excludedBefore = after == nil ? before : nil
    return switch parts[1] {
    case ConfigFields.Capture.windows.field.key.name: isSwitchedOn ? .source(.windows) : nil
    case ConfigFields.Capture.chromeTabs.field.key.name: isSwitchedOn ? .source(.chromeTabs) : nil
    case ConfigFields.Capture.excludedApps.name: excludedBefore.map { .app(bundleID: $0) }
    case ConfigFields.Capture.excludedSites.name: excludedBefore.map { .site(host: $0) }
    default: nil
    }
  }

  public var widensCapture: Bool { captureWidening != nil }

  /// False for every path under `/capture`.
  public var hasStartDay: Bool { Config.pathParts(path).first != ConfigFields.capture.name }
}
