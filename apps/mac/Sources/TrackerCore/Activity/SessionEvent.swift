public struct SessionEvent: Sendable, Equatable, Identifiable {
  public enum What: Sendable, Equatable {
    case ownerPrompted, automationPrompted
    case runStarted
    case runEnded(RunOutcome)
    case ownerAsked(OwnerRequestType)
    case ownerAnswered(OwnerRequestType)
    case subagentStarted(id: String, title: String?)
  }

  public let id: String
  public let at: Int64
  public let what: What
}

extension SessionEvent {
  init?(_ observation: Observation, in session: SessionInfo) {
    let isTopLevel = session.id == session.topLevelID
    let what: What
    switch observation.data {
    case .promptSent where isTopLevel:
      what = observation.isOwnerPrompt(inTopLevelSession: true) ? .ownerPrompted : .automationPrompted
    case .runStarted: what = isTopLevel ? .runStarted : .subagentStarted(id: session.id, title: session.title)
    case .runEnded(let outcome) where isTopLevel: what = .runEnded(outcome)
    case .ownerAsked(_, let type): what = .ownerAsked(type)
    case .ownerAnswered(_, let type): what = .ownerAnswered(type)
    default: return nil
    }
    self.init(id: observation.id, at: observation.at, what: what)
  }
}
