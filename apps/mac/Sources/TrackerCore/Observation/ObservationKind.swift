public enum ObservationKind: String, Sendable, CaseIterable {
  case sessionSeen = "session.seen"
  case sessionRemoved = "session.removed"
  case promptSent = "prompt.sent"
  case runStarted = "run.started"
  case runAlive = "run.alive"
  case runEnded = "run.ended"
  case responseFinished = "response.finished"
  case ownerAsked = "owner.asked"
  case ownerAnswered = "owner.answered"
  case resultViewed = "result.viewed"
  case viewChanged = "view.changed"
  case viewAlive = "view.alive"
  case viewClosed = "view.closed"
  case spoolOpened = "spool.opened"
  case spoolDropped = "spool.dropped"
  case spoolClosed = "spool.closed"
  case inputMinute = "input.minute"
  case screenLocked = "screen.locked"
  case screenUnlocked = "screen.unlocked"
  case systemSlept = "system.slept"
  case systemWoke = "system.woke"
  case timezoneChanged = "timezone.changed"
  case pinStarted = "pin.started"
  case pinEnded = "pin.ended"
  case pauseStarted = "pause.started"
  case pauseEnded = "pause.ended"
}

extension ObservationKind {
  /// Whether the owner or an agent did something. The others say what is there, or that something records.
  public var meansActivity: Bool {
    switch self {
    case .promptSent, .runStarted, .runAlive, .runEnded, .responseFinished, .ownerAsked, .ownerAnswered, .resultViewed,
      .viewAlive, .inputMinute:
      true
    case .sessionSeen, .sessionRemoved, .viewChanged, .viewClosed, .spoolOpened, .spoolDropped, .spoolClosed,
      .screenLocked, .screenUnlocked, .systemSlept, .systemWoke, .timezoneChanged, .pinStarted, .pinEnded,
      .pauseStarted, .pauseEnded:
      false
    }
  }

  var sources: Set<ObservationSource> {
    switch self {
    case .sessionSeen, .promptSent, .runStarted, .runAlive, .runEnded: [.server, .historyImport]
    case .sessionRemoved, .responseFinished, .ownerAsked, .ownerAnswered, .resultViewed: [.server]
    case .viewChanged, .viewAlive, .viewClosed: [.terminal]
    case .spoolOpened, .spoolDropped, .spoolClosed: [.server, .terminal]
    case .inputMinute, .screenLocked, .screenUnlocked, .systemSlept, .systemWoke, .timezoneChanged: [.presence]
    case .pinStarted, .pinEnded, .pauseStarted, .pauseEnded: [.manual]
    }
  }

  var concernsSession: Bool {
    switch self {
    case .sessionSeen, .sessionRemoved, .promptSent, .runStarted, .runAlive, .runEnded, .responseFinished,
      .ownerAsked, .ownerAnswered, .resultViewed:
      true
    case .viewChanged, .viewAlive, .viewClosed, .spoolOpened, .spoolDropped, .spoolClosed, .inputMinute,
      .screenLocked, .screenUnlocked, .systemSlept, .systemWoke, .timezoneChanged, .pinStarted, .pinEnded,
      .pauseStarted, .pauseEnded:
      false
    }
  }
}
