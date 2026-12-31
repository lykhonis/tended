public enum DocumentKind: String, Sendable, Equatable, Codable { case file, folder }

public enum TabAnswer: Sendable, Equatable, Codable {
  case tab(address: String, title: String?)
  case privateWindow
  case unreadable(TabFailure)
}

public enum TabFailure: String, Sendable, Equatable, Codable { case noPermission, noWindow, changed, failed }

public struct WindowReading: Sendable, Equatable, Codable {
  public let app: String?
  public let appName: String?
  public let webAddressApps: [String]
  public let declaresWebAddresses: Bool
  public let manifestParent: String?
  public let startAddress: String?
  public let title: String?
  public let document: String?
  public let documentKind: DocumentKind?
  public let tab: TabAnswer?

  public init(
    app: String?, appName: String?, webAddressApps: [String], declaresWebAddresses: Bool, manifestParent: String?,
    startAddress: String?, title: String?, document: String?, documentKind: DocumentKind?, tab: TabAnswer?
  ) {
    self.app = app
    self.appName = appName
    self.webAddressApps = webAddressApps
    self.declaresWebAddresses = declaresWebAddresses
    self.manifestParent = manifestParent
    self.startAddress = startAddress
    self.title = title
    self.document = document
    self.documentKind = documentKind
    self.tab = tab
  }
}
