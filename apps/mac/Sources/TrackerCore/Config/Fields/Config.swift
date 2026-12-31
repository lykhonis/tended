/// The rules of the configuration.
public enum Config {
  /// What applies when nothing is configured.
  public static let empty = ConfigDocument(
    settings: .defaults, clients: [], ignoredFolders: [], sharedFolders: [],
    ignoredSites: [], ignoredApps: [], capture: .defaults)
}
