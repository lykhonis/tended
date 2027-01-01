import Foundation

/// Reads the tree of a file into a document and collects what is wrong with it. After an issue a default stands in for
/// the value, so that the rest is checked too; such a document must not be used.
struct ConfigReader {
  /// A text that has to be unique, with its place.
  private struct Named {
    let text: String
    let node: ConfigNode
  }

  private(set) var issues: [FoundIssue] = []
  private let current: ConfigDocument
  private var folderPaths: [Named] = []
  private var siteRules: [Named] = []
  private var appRules: [Named] = []

  /// `current` is the configuration in force.
  init(current: ConfigDocument) {
    self.current = current
  }

  /// nil when nothing of the file can be read.
  mutating func document(_ tree: ConfigTree) -> ConfigDocument? {
    guard let root = map(ConfigNode(value: tree, type: ConfigFields.file, place: [])) else { return nil }
    if let version = root.child(ConfigFields.version), let code = version.type.problem(with: version.value) {
      if code == .outOfRange {
        // Another version may have other keys, so nothing else is said about the file.
        issues = []
        reportValue(.unsupportedVersion, version)
        return nil
      }
      reportValue(code, version)
    }
    let document = ConfigDocument(
      settings: settings(in: root), clients: clients(in: root), ignoredFolders: ignoredFolders(in: root),
      sharedFolders: sharedFolders(in: root), ignoredSites: ignoredSites(in: root), ignoredApps: ignoredApps(in: root),
      capture: capture(in: root))
    reportRepeated(folderPaths, as: .duplicatePath, by: FolderPath.key)
    reportRepeated(siteRules, as: .duplicateSite)
    reportRepeatedApps(appRules)
    return document
  }

  private mutating func settings(in root: ConfigNodeMap) -> GlobalSettings {
    guard let node = root.child(ConfigFields.settings), let map = map(node) else { return .defaults }
    return GlobalSettings(
      idleAfterSeconds: value(ConfigFields.Settings.idleAfterSeconds, in: map),
      attendedWaitLimitSeconds: value(ConfigFields.Settings.attendedWaitLimitSeconds, in: map),
      readingSecondsPer1000Tokens: value(ConfigFields.Settings.readingSecondsPer1000Tokens, in: map),
      readingLimitSeconds: value(ConfigFields.Settings.readingLimitSeconds, in: map),
      agentRunLimitSeconds: value(ConfigFields.Settings.agentRunLimitSeconds, in: map),
      roundingStepMinutes: value(ConfigFields.Settings.roundingStepMinutes, in: map),
      roundingMode: value(ConfigFields.Settings.roundingMode, in: map))
  }

  private mutating func ignoredFolders(in root: ConfigNodeMap) -> [String] {
    let paths = texts(ConfigFields.ignoredFolders, in: root)
    folderPaths += paths
    return paths.map(\.text)
  }

  private mutating func sharedFolders(in root: ConfigNodeMap) -> [ConfigSharedFolder] {
    let path = ConfigFields.SharedFolder.path.key
    var folders: [ConfigSharedFolder] = []
    for node in items(ConfigFields.sharedFolders, in: root, namedBy: .valueOf(path)) {
      guard let map = map(node) else { continue }
      folders.append(ConfigSharedFolder(path: folderPath(path, in: map)))
    }
    return folders
  }

  private mutating func folderPath(_ key: ConfigKey, in map: ConfigNodeMap) -> String {
    guard let path = named(key, in: map) else { return "" }
    folderPaths.append(path)
    return path.text
  }

  private mutating func clients(in root: ConfigNodeMap) -> [ConfigClient] {
    var ids: [Named] = []
    var names: [Named] = []
    var clients: [ConfigClient] = []
    for node in items(ConfigFields.clients, in: root, namedBy: .valueOf(ConfigFields.Client.id)) {
      guard let map = map(node) else { continue }
      let id = named(ConfigFields.Client.id, in: map)
      let name = named(ConfigFields.Client.name.key, in: map)
      ids += [id].compactMap(\.self)
      names += [name].compactMap(\.self)
      clients.append(client(id: id?.text ?? "", name: name?.text ?? "", in: map))
    }
    reportRepeated(ids, as: .duplicateID)
    reportRepeated(names, as: .duplicateName)
    reportRemoved(
      current.clients.map(\.id), remaining: clients.map(\.id), key: ConfigFields.clients, in: root)
    return clients
  }

  private mutating func client(id: String, name: String, in map: ConfigNodeMap) -> ConfigClient {
    let projects = projects(in: map)
    if let client = current.clients.first(where: { $0.id == id }) {
      reportRemoved(
        client.projects.map(\.id), remaining: projects.map(\.id), key: ConfigFields.Client.projects, in: map)
    }
    let projectIDs = Set(projects.map(\.id))
    return ConfigClient(
      id: id, name: name, archived: value(ConfigFields.Client.archived, in: map), terms: terms(in: map),
      projects: projects, folders: folders(in: map, projectIDs: projectIDs),
      sites: sites(in: map, projectIDs: projectIDs), apps: apps(in: map, projectIDs: projectIDs))
  }

  private mutating func projects(in client: ConfigNodeMap) -> [ConfigProject] {
    var ids: [Named] = []
    var names: [Named] = []
    var projects: [ConfigProject] = []
    for node in items(ConfigFields.Client.projects, in: client, namedBy: .valueOf(ConfigFields.Project.id)) {
      guard let map = map(node) else { continue }
      let id = named(ConfigFields.Project.id, in: map)
      let name = named(ConfigFields.Project.name.key, in: map)
      ids += [id].compactMap(\.self)
      names += [name].compactMap(\.self)
      projects.append(
        ConfigProject(
          id: id?.text ?? "", name: name?.text ?? "", archived: value(ConfigFields.Project.archived, in: map)))
    }
    reportRepeated(ids, as: .duplicateID)
    reportRepeated(names, as: .duplicateName)
    return projects
  }

  private mutating func folders(in client: ConfigNodeMap, projectIDs: Set<String>) -> [ConfigFolder] {
    var folders: [ConfigFolder] = []
    for node in items(ConfigFields.Client.folders, in: client, namedBy: .valueOf(ConfigFields.Folder.path.key)) {
      guard let map = map(node) else { continue }
      let path = folderPath(ConfigFields.Folder.path.key, in: map)
      folders.append(
        ConfigFolder(path: path, projectID: projectID(ConfigFields.Folder.project, in: map, of: projectIDs)))
    }
    return folders
  }

  private mutating func sites(in client: ConfigNodeMap, projectIDs: Set<String>) -> [ConfigSite] {
    var sites: [ConfigSite] = []
    for node in items(ConfigFields.Client.sites, in: client, namedBy: .site) {
      guard let map = map(node) else { continue }
      sites.append(
        ConfigSite(site: site(in: map), projectID: projectID(ConfigFields.Site.project, in: map, of: projectIDs)))
    }
    return sites
  }

  private mutating func ignoredSites(in root: ConfigNodeMap) -> [SitePattern] {
    var sites: [SitePattern] = []
    for node in items(ConfigFields.ignoredSites, in: root, namedBy: .site) {
      guard let map = map(node) else { continue }
      sites.append(site(in: map))
    }
    return sites
  }

  /// One with a wrong part is not held against the others, because it may be meant as another site.
  private mutating func site(in map: ConfigNodeMap) -> SitePattern {
    let issuesBefore = issues.count
    let host = named(ConfigFields.Site.host.key, in: map)
    let site = SitePattern(
      host: host?.text ?? "", port: value(ConfigFields.Site.port, in: map),
      path: value(ConfigFields.Site.path, in: map))
    if let host, issues.count == issuesBefore { siteRules.append(Named(text: site.text, node: host.node)) }
    return site
  }

  private mutating func apps(in client: ConfigNodeMap, projectIDs: Set<String>) -> [ConfigApp] {
    let bundle = ConfigFields.App.bundle.key
    var apps: [ConfigApp] = []
    for node in items(ConfigFields.Client.apps, in: client, namedBy: .valueOf(bundle)) {
      guard let map = map(node) else { continue }
      let bundleID = named(bundle, in: map)
      appRules += [bundleID].compactMap(\.self)
      apps.append(
        ConfigApp(
          bundleID: bundleID?.text ?? "", projectID: projectID(ConfigFields.App.project, in: map, of: projectIDs)))
    }
    return apps
  }

  private mutating func ignoredApps(in root: ConfigNodeMap) -> [String] {
    let ignored = texts(ConfigFields.ignoredApps, in: root)
    appRules += ignored
    return ignored.map(\.text)
  }

  private mutating func capture(in root: ConfigNodeMap) -> CaptureSettings {
    guard let node = root.child(ConfigFields.capture), let map = map(node) else { return .defaults }
    let apps = texts(ConfigFields.Capture.excludedApps, in: map)
    let sites = texts(ConfigFields.Capture.excludedSites, in: map)
    reportRepeatedApps(apps)
    reportRepeated(sites, as: .duplicateSite)
    return CaptureSettings(
      windows: value(ConfigFields.Capture.windows, in: map),
      chromeTabs: value(ConfigFields.Capture.chromeTabs, in: map),
      excludedApps: apps.map(\.text), excludedSites: sites.map(\.text))
  }

  private mutating func projectID<Owner>(
    _ project: ConfigSetting<Owner, String?>, in map: ConfigNodeMap, of projectIDs: Set<String>
  ) -> String? {
    let projectID = value(project, in: map)
    if let projectID, !projectIDs.contains(projectID), let node = map.child(project.field.key) {
      report(.unknownProject, node.place, node.mark, "This client has no project with this id.")
    }
    return projectID
  }

  private mutating func terms(in client: ConfigNodeMap) -> BillingTerms {
    reportIncompletePrice(in: client)
    let currency = value(ConfigFields.Terms.currency, in: client)
    return BillingTerms(
      rate: Rate(value(ConfigFields.Terms.rate, in: client), currency),
      agentBilled: value(ConfigFields.Terms.agentBilled, in: client),
      agentRate: Rate(value(ConfigFields.Terms.agentRate, in: client), currency),
      agentGrouping: value(ConfigFields.Terms.agentGrouping, in: client),
      attendedWaitBilled: value(ConfigFields.Terms.attendedWaitBilled, in: client),
      attendedWaitLimitSeconds: value(ConfigFields.Terms.attendedWaitLimitSeconds, in: client),
      roundingStepMinutes: value(ConfigFields.Terms.roundingStepMinutes, in: client),
      roundingMode: value(ConfigFields.Terms.roundingMode, in: client))
  }

  /// A rate and a currency come together, and an agent rate needs both.
  private mutating func reportIncompletePrice(in client: ConfigNodeMap) {
    let (rateKey, currencyKey) = (ConfigFields.Terms.rate.field.key, ConfigFields.Terms.currency.field.key)
    let (rate, currency) = (client.child(rateKey), client.child(currencyKey))
    let agentRate = client.child(ConfigFields.Terms.agentRate.field.key)
    if currency == nil, let amount = rate ?? agentRate {
      report(.currencyMissing, client.place(of: currencyKey), amount.mark, "A rate needs a currency.")
    }
    if rate == nil, let other = currency ?? agentRate {
      let detail = "The client needs a `\(rateKey.name)`, because it has a currency or an agent rate."
      report(.missingKey, client.place(of: rateKey), other.mark, detail)
    }
  }

  private mutating func map(_ node: ConfigNode) -> ConfigNodeMap? {
    guard case .map(let entries, let mark) = node.value, case .map(let keys) = node.type else {
      reportValue(.wrongType, node)
      return nil
    }
    let keysByName = Dictionary(keys.map { ($0.name, $0) }, uniquingKeysWith: { $1 })
    var children: [String: ConfigNode] = [:]
    let allowed = keys.map(\.name).joined(separator: ", ")
    let unknown = "Not a key of this map. Allowed: \(allowed)."
    for entry in entries {
      let place = node.place + [entry.key]
      if !entry.isLonger(thanEvery: keys), let key = keysByName[entry.key] {
        children[key.name] = ConfigNode(value: entry.value, type: key.type, place: place)
      } else {
        report(.unknownKey, place, entry.keyMark, unknown)
      }
    }
    for key in keys where key.isRequired && children[key.name] == nil {
      report(.missingKey, node.place + [key.name], mark, "The key `\(key.name)` is required.")
    }
    return ConfigNodeMap(node: node, children: children)
  }

  private mutating func items(
    _ key: ConfigKey, in map: ConfigNodeMap, namedBy name: ConfigItemName = .value
  ) -> [ConfigNode] {
    if let list = map.child(key), let code = list.type.problem(with: list.value) { reportValue(code, list) }
    return map.items(key, namedBy: name)
  }

  private mutating func texts(_ key: ConfigKey, in map: ConfigNodeMap) -> [Named] {
    items(key, in: map).compactMap { named($0) }
  }

  private mutating func value<Owner, Value: ConfigReadable>(
    _ setting: ConfigSetting<Owner, Value>, in map: ConfigNodeMap
  ) -> Value {
    map.child(setting.field.key).flatMap { value($0) } ?? setting.defaultValue
  }

  /// A required text.
  private mutating func named(_ key: ConfigKey, in map: ConfigNodeMap) -> Named? {
    map.child(key).flatMap { named($0) }
  }

  private mutating func named(_ node: ConfigNode) -> Named? {
    value(node).map { Named(text: $0, node: node) }
  }

  private mutating func value<Value: ConfigReadable>(_ node: ConfigNode) -> Value? {
    if let code = node.type.problem(with: node.value) {
      reportValue(code, node)
      return nil
    }
    guard case .scalar(let text, _, _) = node.value, let value = Value(configText: text) else {
      reportValue(.wrongType, node)
      return nil
    }
    return value
  }

  private mutating func reportRepeatedApps(_ apps: [Named]) {
    reportRepeated(apps, as: .duplicateApp, by: AppIdentifier.key)
  }

  private mutating func reportRepeated(_ values: [Named], as code: ConfigIssueCode, by key: (String) -> String = \.self)
  {
    var first: [String: Named] = [:]
    for value in values.sorted(by: { SourceMark.isBefore($0.node.mark, $1.node.mark) }) {
      let key = key(value.text)
      if let earlier = first[key] {
        let line = earlier.node.mark.map { " in line \($0.line)" } ?? ""
        let letterCase = earlier.text == value.text ? "" : ", and upper or lower case makes no difference"
        report(code, value.node.place, value.node.mark, "This value is already used\(line)\(letterCase).")
      } else {
        first[key] = value
      }
    }
  }

  private mutating func reportRemoved(
    _ ids: [String], remaining: [String], key: ConfigKey, in map: ConfigNodeMap
  ) {
    let archived = ConfigFields.Client.archived.field.key.name
    for id in ids where !remaining.contains(id) {
      report(
        .removedID, map.place(of: key) + [id], (map.child(key) ?? map.node).mark,
        "An id in force cannot be changed or removed. Put it back, with `\(archived): true` to hide it.")
    }
  }

  private mutating func reportValue(_ code: ConfigIssueCode, _ node: ConfigNode) {
    report(code, node.place, node.mark, "Must be \(node.type.allowed).")
  }

  private mutating func report(
    _ code: ConfigIssueCode, _ place: [String], _ mark: SourceMark?, _ detail: String
  ) {
    issues.append(FoundIssue(code: code, place: place, mark: mark, detail: detail))
  }
}
