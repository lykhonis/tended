import Foundation

public enum RunOutcome: String, Sendable, Codable {
  case succeeded, failed, interrupted
  /// The history import cannot see how a run ended.
  case unknown
}

public enum OwnerRequestType: String, Sendable, Codable {
  case permission, form
}

/// What an observation says, typed by its kind.
public enum ObservationData: Sendable, Equatable {
  case sessionSeen(SessionFacts)
  case sessionRemoved
  case promptSent(messageID: String, automation: Bool)
  case runStarted
  case runAlive
  case runEnded(outcome: RunOutcome)
  case responseFinished(outputTokens: Int)
  case ownerAsked(requestID: String, type: OwnerRequestType)
  case ownerAnswered(requestID: String, type: OwnerRequestType)
  case resultViewed(finishedAt: Int64)
  case viewChanged(instanceID: String, focus: TerminalFocus)
  case viewAlive(instanceID: String)
  case viewClosed(instanceID: String)
  case spoolOpened
  case spoolDropped(count: Int, reason: DropReason)
  case spoolClosed
  case inputMinute(lastInputAt: Int64)
  case screenLocked
  case screenUnlocked
  case systemSlept
  case systemWoke
  case timezoneChanged(identifier: String)
  case pinStarted(clientID: String, projectID: String?)
  case pinEnded
  case pauseStarted
  case pauseEnded

  public var kind: ObservationKind {
    switch self {
    case .sessionSeen: .sessionSeen
    case .sessionRemoved: .sessionRemoved
    case .promptSent: .promptSent
    case .runStarted: .runStarted
    case .runAlive: .runAlive
    case .runEnded: .runEnded
    case .responseFinished: .responseFinished
    case .ownerAsked: .ownerAsked
    case .ownerAnswered: .ownerAnswered
    case .resultViewed: .resultViewed
    case .viewChanged: .viewChanged
    case .viewAlive: .viewAlive
    case .viewClosed: .viewClosed
    case .spoolOpened: .spoolOpened
    case .spoolDropped: .spoolDropped
    case .spoolClosed: .spoolClosed
    case .inputMinute: .inputMinute
    case .screenLocked: .screenLocked
    case .screenUnlocked: .screenUnlocked
    case .systemSlept: .systemSlept
    case .systemWoke: .systemWoke
    case .timezoneChanged: .timezoneChanged
    case .pinStarted: .pinStarted
    case .pinEnded: .pinEnded
    case .pauseStarted: .pauseStarted
    case .pauseEnded: .pauseEnded
    }
  }
}

extension ObservationData: Encodable, DecodableWithConfiguration {
  private enum CodingKeys: CodingKey {
    case messageID, automation, outcome, outputTokens, requestID, type, finishedAt, instanceID, focus, count, reason,
      lastInputAt, identifier, clientID, projectID
  }

  /// The encoded data does not name its kind, so the reader gives it.
  public init(from decoder: any Decoder, configuration kind: ObservationKind) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    func value<Value: Decodable>(_ key: CodingKeys) throws -> Value { try container.decode(Value.self, forKey: key) }

    switch kind {
    case .sessionSeen: self = .sessionSeen(try SessionFacts(from: decoder))
    case .sessionRemoved: self = .sessionRemoved
    case .promptSent: self = .promptSent(messageID: try value(.messageID), automation: try value(.automation))
    case .runStarted: self = .runStarted
    case .runAlive: self = .runAlive
    case .runEnded: self = .runEnded(outcome: try value(.outcome))
    case .responseFinished: self = .responseFinished(outputTokens: try value(.outputTokens))
    case .ownerAsked: self = .ownerAsked(requestID: try value(.requestID), type: try value(.type))
    case .ownerAnswered: self = .ownerAnswered(requestID: try value(.requestID), type: try value(.type))
    case .resultViewed: self = .resultViewed(finishedAt: try value(.finishedAt))
    case .viewChanged: self = .viewChanged(instanceID: try value(.instanceID), focus: try value(.focus))
    case .viewAlive: self = .viewAlive(instanceID: try value(.instanceID))
    case .viewClosed: self = .viewClosed(instanceID: try value(.instanceID))
    case .spoolOpened: self = .spoolOpened
    case .spoolDropped: self = .spoolDropped(count: try value(.count), reason: try value(.reason))
    case .spoolClosed: self = .spoolClosed
    case .inputMinute: self = .inputMinute(lastInputAt: try value(.lastInputAt))
    case .screenLocked: self = .screenLocked
    case .screenUnlocked: self = .screenUnlocked
    case .systemSlept: self = .systemSlept
    case .systemWoke: self = .systemWoke
    case .timezoneChanged: self = .timezoneChanged(identifier: try value(.identifier))
    case .pinStarted:
      self = .pinStarted(
        clientID: try value(.clientID), projectID: try container.decodeWhenPresent(String.self, forKey: .projectID))
    case .pinEnded: self = .pinEnded
    case .pauseStarted: self = .pauseStarted
    case .pauseEnded: self = .pauseEnded
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .sessionSeen(let facts):
      try facts.encode(to: encoder)
    case .promptSent(let messageID, let automation):
      try container.encode(messageID, forKey: .messageID)
      try container.encode(automation, forKey: .automation)
    case .runEnded(let outcome):
      try container.encode(outcome, forKey: .outcome)
    case .responseFinished(let outputTokens):
      try container.encode(outputTokens, forKey: .outputTokens)
    case .ownerAsked(let requestID, let type), .ownerAnswered(let requestID, let type):
      try container.encode(requestID, forKey: .requestID)
      try container.encode(type, forKey: .type)
    case .resultViewed(let finishedAt):
      try container.encode(finishedAt, forKey: .finishedAt)
    case .viewChanged(let instanceID, let focus):
      try container.encode(instanceID, forKey: .instanceID)
      try container.encode(focus, forKey: .focus)
    case .viewAlive(let instanceID), .viewClosed(let instanceID):
      try container.encode(instanceID, forKey: .instanceID)
    case .spoolDropped(let count, let reason):
      try container.encode(count, forKey: .count)
      try container.encode(reason, forKey: .reason)
    case .inputMinute(let lastInputAt):
      try container.encode(lastInputAt, forKey: .lastInputAt)
    case .timezoneChanged(let identifier):
      try container.encode(identifier, forKey: .identifier)
    case .pinStarted(let clientID, let projectID):
      try container.encode(clientID, forKey: .clientID)
      try container.encodeIfPresent(projectID, forKey: .projectID)
    case .sessionRemoved, .runStarted, .runAlive, .spoolOpened, .spoolClosed, .screenLocked, .screenUnlocked,
      .systemSlept, .systemWoke, .pinEnded, .pauseStarted, .pauseEnded:
      break
    }
  }
}
