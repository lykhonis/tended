public struct WebAppOrigin: Sendable, Equatable, Codable {
  public let parent: String
  public let host: String

  public init(parent: String, host: String) {
    self.parent = parent
    self.host = host
  }
}

public struct ShownWindow: Sendable, Equatable, Codable {
  public let app: String
  public let appName: String?
  public let title: String?
  public let document: String?
  public let documentKind: DocumentKind?
  public let address: WebAddress?
  public let webApp: WebAppOrigin?

  public init(
    app: String, appName: String?, title: String?, document: String?, documentKind: DocumentKind?,
    address: WebAddress?, webApp: WebAppOrigin?
  ) {
    self.app = app
    self.appName = appName
    self.title = title
    self.document = document
    self.documentKind = documentKind
    self.address = address
    self.webApp = webApp
  }
}

public enum WindowFront: Sendable, Equatable, Codable {
  case shown(ShownWindow)
  case withheld
  case none

  private enum State: String, Codable { case shown, withheld, none }

  private enum Key: String, CodingKey {
    case state, app, appName, title, document, documentKind, address, webApp
  }

  private struct AnyKey: CodingKey {
    let stringValue: String
    let intValue: Int? = nil

    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: Key.self)
    switch try container.decode(State.self, forKey: .state) {
    case .withheld:
      try Self.checkStateIsAlone(in: decoder)
      self = .withheld
    case .none:
      try Self.checkStateIsAlone(in: decoder)
      self = .none
    case .shown:
      self = .shown(
        ShownWindow(
          app: try container.decode(String.self, forKey: .app),
          appName: try container.decodeWhenPresent(String.self, forKey: .appName),
          title: try container.decodeWhenPresent(String.self, forKey: .title),
          document: try container.decodeWhenPresent(String.self, forKey: .document),
          documentKind: try container.decodeWhenPresent(DocumentKind.self, forKey: .documentKind),
          address: try container.decodeWhenPresent(WebAddress.self, forKey: .address),
          webApp: try container.decodeWhenPresent(WebAppOrigin.self, forKey: .webApp)))
    }
  }

  private static func checkStateIsAlone(in decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: AnyKey.self).allKeys
    guard fields.map(\.stringValue) == [Key.state.rawValue] else {
      throw DecodingError.dataCorrupted(
        .init(codingPath: decoder.codingPath, debugDescription: "A state that shows nothing carries another field"))
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: Key.self)
    switch self {
    case .withheld: try container.encode(State.withheld, forKey: .state)
    case .none: try container.encode(State.none, forKey: .state)
    case .shown(let window):
      try container.encode(State.shown, forKey: .state)
      try container.encode(window.app, forKey: .app)
      try container.encodeIfPresent(window.appName, forKey: .appName)
      try container.encodeIfPresent(window.title, forKey: .title)
      try container.encodeIfPresent(window.document, forKey: .document)
      try container.encodeIfPresent(window.documentKind, forKey: .documentKind)
      try container.encodeIfPresent(window.address, forKey: .address)
      try container.encodeIfPresent(window.webApp, forKey: .webApp)
    }
  }
}
