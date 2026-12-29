extension Observation {
  /// A prompt the owner sent, not an automation, in a session without a parent.
  public func isOwnerPrompt(inTopLevelSession isTopLevel: Bool) -> Bool {
    guard case .promptSent(_, automation: false) = data else { return false }
    return isTopLevel
  }

  /// An owner prompt, an answer to a request, or a look at a result.
  public func isOwnerAction(inTopLevelSession isTopLevel: Bool) -> Bool {
    switch data {
    case .ownerAnswered, .resultViewed: true
    case .promptSent: isOwnerPrompt(inTopLevelSession: isTopLevel)
    case .sessionSeen, .sessionRemoved, .runStarted, .runAlive, .runEnded, .responseFinished, .ownerAsked,
      .viewChanged, .viewAlive, .viewClosed, .spoolOpened, .spoolDropped, .spoolClosed, .inputMinute, .screenLocked,
      .screenUnlocked, .systemSlept, .systemWoke, .timezoneChanged, .pinStarted, .pinEnded, .pauseStarted, .pauseEnded:
      false
    }
  }
}
