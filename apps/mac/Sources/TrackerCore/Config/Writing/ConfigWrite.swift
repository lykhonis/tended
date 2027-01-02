extension Config {
  /// The document as the file holds it: the keys in a fixed order, and only values that differ from a default.
  public static func write(_ document: ConfigDocument) -> ConfigTree {
    let clients = document.clients.map { client in
      map(
        [entry(ConfigFields.Client.id, client.id)]
          + entries([ConfigFields.Client.name, ConfigFields.Client.archived.field], of: client)
          + entries(ConfigFields.Terms.all, of: client.terms)
          + list(ConfigFields.Client.projects, client.projects.map(tree))
          + list(ConfigFields.Client.folders, client.folders.map { map(entries(ConfigFields.Folder.all, of: $0)) })
          + list(ConfigFields.Client.sites, client.sites.map(tree))
          + list(ConfigFields.Client.apps, client.apps.map { map(entries(ConfigFields.App.all, of: $0)) }))
    }
    let sharedFolders = document.sharedFolders.map { map(entries(ConfigFields.SharedFolder.all, of: $0)) }
    let ignoredSites = document.ignoredSites.map { map(entries(ConfigFields.Site.pattern, of: $0)) }
    return map(
      [entry(ConfigFields.version, String(ConfigFields.currentVersion))]
        + section(ConfigFields.settings, entries(ConfigFields.Settings.all, of: document.settings))
        + list(ConfigFields.clients, clients)
        + list(ConfigFields.ignoredFolders, texts(document.ignoredFolders, ConfigFields.folderPath))
        + list(ConfigFields.sharedFolders, sharedFolders)
        + list(ConfigFields.ignoredSites, ignoredSites)
        + list(ConfigFields.ignoredApps, texts(document.ignoredApps, ConfigFields.bundle))
        + section(ConfigFields.capture, entries(of: document.capture)))
  }

  private static func entries(of capture: CaptureSettings) -> [ConfigTreeEntry] {
    entries(ConfigFields.Capture.switches, of: capture)
      + list(ConfigFields.Capture.excludedApps, texts(capture.excludedApps, ConfigFields.bundle))
      + list(ConfigFields.Capture.excludedSites, texts(capture.excludedSites, ConfigFields.host))
  }

  private static func tree(_ project: ConfigProject) -> ConfigTree {
    map(
      [entry(ConfigFields.Project.id, project.id)]
        + entries([ConfigFields.Project.name, ConfigFields.Project.archived.field], of: project))
  }

  private static func tree(_ site: ConfigSite) -> ConfigTree {
    map(entries(ConfigFields.Site.pattern, of: site.site) + entries([ConfigFields.Site.project.field], of: site))
  }

  private static func entries<Owner>(_ fields: [ConfigField<Owner>], of owner: Owner) -> [ConfigTreeEntry] {
    fields.compactMap { field in
      field.text(owner).flatMap { $0 == field.key.defaultText ? nil : entry(field.key, $0) }
    }
  }

  private static func section(_ key: ConfigKey, _ entries: [ConfigTreeEntry]) -> [ConfigTreeEntry] {
    entries.isEmpty ? [] : [entry(key, map(entries))]
  }

  private static func texts(_ items: [String], _ type: ConfigType) -> [ConfigTree] {
    items.map { scalar($0, type) }
  }

  private static func list(_ key: ConfigKey, _ items: [ConfigTree]) -> [ConfigTreeEntry] {
    items.isEmpty ? [] : [entry(key, .list(items, nil))]
  }

  private static func entry(_ key: ConfigKey, _ text: String) -> ConfigTreeEntry {
    entry(key, scalar(text, key.type))
  }

  private static func entry(_ key: ConfigKey, _ value: ConfigTree) -> ConfigTreeEntry {
    ConfigTreeEntry(key: key.name, keyMark: nil, value: value)
  }

  private static func map(_ entries: [ConfigTreeEntry]) -> ConfigTree {
    .map(entries, nil)
  }

  /// Quoted unless the type forbids it, so that no reader of YAML takes a text for a number or a boolean.
  private static func scalar(_ text: String, _ type: ConfigType) -> ConfigTree {
    switch type {
    case .integer, .boolean: .scalar(text, quoted: false, nil)
    case .choice, .amount, .currency, .text, .line, .path, .host, .sitePath, .bundle, .list, .map:
      .scalar(text, quoted: true, nil)
    }
  }
}
