/// The stretch of a top-level session from one prompt to the next. It is the unit that gets a client.
struct Turn {
  enum Opener {
    /// Nobody: the time before the first prompt.
    case none
    case owner, automation
  }

  let start: Int64
  let opener: Opener

  /// The turns of one top-level session, in order. Of two that start in the same moment the later one has it.
  static func all(firstSeenAt: Int64, prompts: [Observation]) -> [Turn] {
    [Turn(start: firstSeenAt, opener: .none)]
      + prompts.map { prompt in
        Turn(start: prompt.at, opener: prompt.isOwnerPrompt(inTopLevelSession: true) ? .owner : .automation)
      }
  }
}
