public enum WindowProposal {
  /// The document with the rule that gives this window the target: a folder rule when it has a document, else a
  /// site rule for the host of its address, with the port when the address stores one, else an app rule. The folder
  /// rule is for the document itself when its kind is `folder`, for the folder that holds it when its kind is `file`,
  /// and for the path itself when the kind is not known, which is the narrowest rule. nil when the window has none
  /// of the three or the target is `unassigned`. nil also when a rule decides the window already (`decidedBy` is not
  /// `none`): that is a shared folder, whose time waits for the owner, and no folder, site or app rule is proposed
  /// in its place.
  public static func rule(
    for window: ShownWindow, decidedBy: WindowRule, target: Target, in document: ConfigDocument
  ) -> ConfigDocument? {
    guard decidedBy == .none else { return nil }
    switch target {
    case .unassigned: return nil
    case .ignored: return ignoring(window, in: document)
    case .client(let clientID, let projectID): return assigning(window, to: clientID, project: projectID, in: document)
    }
  }

  /// The document with this window excluded: its site when it has an address with a host, else its app.
  public static func excluding(_ window: ShownWindow, in document: ConfigDocument) -> ConfigDocument {
    let capture = document.capture
    guard let host = host(of: window) else { return document.replacing(capture: capture.excluding(app: window.app)) }
    return document.replacing(capture: capture.excluding(site: host))
  }

  private static func host(of window: ShownWindow) -> String? {
    let host = window.address?.host.map(WebAddress.comparableHost)
    return host?.isEmpty == false ? host : nil
  }

  private enum Folder {
    case noDocument
    case noFolder
    case path(String)
  }

  private static func folder(of window: ShownWindow) -> Folder {
    guard let path = window.document else { return .noDocument }
    switch window.documentKind {
    case .folder, nil: return .path(path)
    case .file:
      let parent = FolderPath.names(in: path).dropLast().joined(separator: "/")
      return parent.isEmpty ? .noFolder : .path(parent)
    }
  }

  private static func site(of window: ShownWindow) -> SitePattern? {
    host(of: window).map { SitePattern(host: $0, port: window.address?.port, path: nil) }
  }

  private static func assigning(
    _ window: ShownWindow, to clientID: String, project projectID: String?, in document: ConfigDocument
  ) -> ConfigDocument? {
    guard let client = document.clients.first(where: { $0.id == clientID }) else { return nil }
    let changed: ConfigClient
    switch folder(of: window) {
    case .path(let path):
      changed = client.replacing(folders: client.folders + [ConfigFolder(path: path, projectID: projectID)])
    case .noFolder:
      return nil
    case .noDocument:
      if let site = site(of: window) {
        changed = client.replacing(sites: client.sites + [ConfigSite(site: site, projectID: projectID)])
      } else {
        changed = client.replacing(apps: client.apps + [ConfigApp(bundleID: window.app, projectID: projectID)])
      }
    }
    return document.replacing(clients: document.clients.map { $0.id == clientID ? changed : $0 })
  }

  private static func ignoring(_ window: ShownWindow, in document: ConfigDocument) -> ConfigDocument? {
    switch folder(of: window) {
    case .path(let path): return document.replacing(ignoredFolders: document.ignoredFolders + [path])
    case .noFolder: return nil
    case .noDocument:
      if let site = site(of: window) { return document.replacing(ignoredSites: document.ignoredSites + [site]) }
      return document.replacing(ignoredApps: document.ignoredApps + [window.app])
    }
  }
}
