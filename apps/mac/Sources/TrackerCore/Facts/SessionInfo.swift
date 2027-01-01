public struct FolderChange: Sendable, Equatable, Codable {
  public let at: Int64
  public let directory: String

  public init(at: Int64, directory: String) {
    self.at = at
    self.directory = directory
  }
}

/// What is known about one session from all its observations.
public struct SessionInfo: Sendable, Equatable, Codable {
  public let id: String
  public let parentID: String?
  /// Its own identifier when it has no parent.
  public let topLevelID: String
  public let title: String?
  /// The earliest of its creation times and its observations.
  public let firstSeenAt: Int64
  /// Every folder it was seen in, in order; empty when none is known.
  public let folders: [FolderChange]

  public init(
    id: String, parentID: String?, topLevelID: String, title: String?, firstSeenAt: Int64, folders: [FolderChange]
  ) {
    self.id = id
    self.parentID = parentID
    self.topLevelID = topLevelID
    self.title = title
    self.firstSeenAt = firstSeenAt
    self.folders = folders
  }

  /// The folder at a moment; before the first known one, that one.
  func folder(at moment: Int64) -> String? {
    (folders.last(atOrBefore: moment, by: \.at) ?? folders.first)?.directory
  }
}

extension [SessionInfo] {
  public var byID: [String: SessionInfo] {
    Dictionary(map { ($0.id, $0) }, uniquingKeysWith: { $1 })
  }

  var topLevelIDs: [String: String] {
    Dictionary(map { ($0.id, $0.topLevelID) }, uniquingKeysWith: { $1 })
  }
}
