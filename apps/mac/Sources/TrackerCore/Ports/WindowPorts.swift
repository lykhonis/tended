public struct FrontApp: Sendable, Equatable {
  public let processID: Int32
  public let bundleID: String?
  public let name: String?
  public let declaresWebAddresses: Bool
  public let manifestParent: String?
  public let startAddress: String?

  public init(
    processID: Int32, bundleID: String?, name: String?, declaresWebAddresses: Bool, manifestParent: String?,
    startAddress: String?
  ) {
    self.processID = processID
    self.bundleID = bundleID
    self.name = name
    self.declaresWebAddresses = declaresWebAddresses
    self.manifestParent = manifestParent
    self.startAddress = startAddress
  }
}

public struct WindowFacts: Sendable, Equatable {
  public let title: String?
  public let document: String?
  public let documentKind: DocumentKind?

  public init(title: String?, document: String?, documentKind: DocumentKind?) {
    self.title = title
    self.document = document
    self.documentKind = documentKind
  }
}

public enum WindowReadFailure: Error, Sendable, Equatable { case noPermission, noAnswer }

public protocol WindowSystem: Sendable {
  func changes() -> AsyncStream<Void>

  func frontApp() -> FrontApp?

  func webAddressApps() -> [String]

  func window(of app: FrontApp) throws(WindowReadFailure) -> WindowFacts
}

public protocol TabReading: Sendable {
  var browser: String { get }

  // By process, because a request to a browser by its name would start one that does not run.
  func activeTab(processID: Int32) async -> TabAnswer
}

public struct TimedReading: Sendable, Equatable, Codable {
  public enum Content: Sendable, Equatable, Codable {
    case reading(WindowReading)
    case skipped
  }

  public let at: Int64
  public let content: Content

  public init(at: Int64, content: Content) {
    self.at = at
    self.content = content
  }
}
