public enum WorkPlace: Sendable, Hashable, Codable {
  case folder(String)
  case sharedFolder(String)
  case noFolder
  case otherApps
}

public struct PlaceSession: Sendable, Equatable, Codable {
  public let sessionID: String
  public let time: UnassignedTime
  /// The ranges `time` is the length of.
  public let attention: [TimeRange]
  public let agent: [TimeRange]
}

public struct UnassignedPlace: Sendable, Equatable, Codable {
  public let place: WorkPlace
  public let time: UnassignedTime
  public let attention: [TimeRange]
  public let agent: [TimeRange]
  public let sessions: [PlaceSession]
}

public struct PlaceDay: Sendable, Equatable, Codable {
  public let day: LocalDay
  public let places: [UnassignedPlace]
}

extension WorkPlace {
  init(folder: String?, decision: TargetDecision) {
    guard let folder else {
      self = .noFolder
      return
    }
    if case .folderRule = decision.source {
      self = .sharedFolder(folder)
    } else {
      self = .folder(folder)
    }
  }
}
