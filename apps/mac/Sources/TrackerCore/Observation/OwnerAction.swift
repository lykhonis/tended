extension Observation {
  /// A prompt the owner sent, not an automation, in a session without a parent.
  public func isOwnerPrompt(inTopLevelSession isTopLevel: Bool) -> Bool {
    guard case .promptSent(_, automation: false) = data else { return false }
    return isTopLevel
  }

  public func ownerActionSessionID(topLevelIDs: [String: String]) -> String? {
    guard let sessionID else { return nil }
    switch data {
    case .ownerAnswered, .resultViewed: return sessionID
    case .promptSent: return isOwnerPrompt(inTopLevelSession: topLevelIDs[sessionID] == sessionID) ? sessionID : nil
    case .sessionSeen, .sessionRemoved, .runStarted, .runAlive, .runEnded, .responseFinished, .ownerAsked,
      .viewChanged, .viewAlive, .viewClosed, .spoolOpened, .spoolDropped, .spoolClosed, .inputMinute, .screenLocked,
      .screenUnlocked, .systemSlept, .systemWoke, .timezoneChanged, .pinStarted, .pinEnded, .windowFront:
      return nil
    }
  }
}
