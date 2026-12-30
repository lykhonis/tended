import TrackerCore

/// Writes down what happened as the plugin and the app record it. The same calls give the same observations.
struct SampleRecorder {
  struct Session {
    let id: String
    let folder: String
    let title: String
    var parentID: String?
  }

  static let minute = ClockMinute.milliseconds
  private static let window = "sample-window"

  private(set) var observations: [Observation] = []

  mutating func add(_ data: ObservationData, from source: ObservationSource, session: String? = nil, at: Int64) {
    let id = "sample-\(observations.count + 1)"
    observations.append(Observation(id: id, source: source, at: at, sessionID: session, data: data))
  }

  mutating func open(_ session: Session, at: Int64) {
    let facts = SessionFacts(
      directory: session.folder, projectID: "sample-project", parentID: session.parentID, title: session.title,
      createdAt: at)
    add(.sessionSeen(facts), from: .server, session: session.id, at: at)
  }

  /// A prompt and the run it starts. Without a length the run is still open at `end`.
  mutating func prompt(
    _ session: Session, at: Int64, minutes: Int64?, openUntil end: Int64 = 0, automation: Bool = false
  ) {
    let message = "sample-message-\(observations.count + 1)"
    add(.promptSent(messageID: message, automation: automation), from: .server, session: session.id, at: at)
    let start = at + 200
    let last = minutes.map { start + $0 * Self.minute } ?? end
    add(.runStarted, from: .server, session: session.id, at: start)
    for sign in stride(from: start + Self.minute, through: last, by: Int(Self.minute)) where sign != last {
      add(.runAlive, from: .server, session: session.id, at: sign)
    }
    guard minutes != nil else { return }
    add(.responseFinished(outputTokens: 1200), from: .server, session: session.id, at: last)
    add(.runEnded(outcome: .succeeded), from: .server, session: session.id, at: last)
  }

  /// The one terminal shows the session with the focus, or is not in front.
  mutating func look(at session: Session?, from start: Int64, to end: Int64) {
    let focus: TerminalFocus = session == nil ? .notFocused : .focused
    add(.viewChanged(instanceID: Self.window, focus: focus), from: .terminal, session: session?.id, at: start)
    guard let session else { return }
    for sign in stride(from: start + Self.minute, to: end, by: Int(Self.minute)) {
      add(.viewAlive(instanceID: Self.window), from: .terminal, session: session.id, at: sign)
    }
  }

  mutating func closeTerminal(at: Int64) {
    add(.viewClosed(instanceID: Self.window), from: .terminal, at: at)
  }

  /// Input in every whole minute between these.
  mutating func input(from start: Int64, to end: Int64) {
    let first = (start + Self.minute - 1) / Self.minute * Self.minute
    for minute in stride(from: first, through: end - Self.minute, by: Int(Self.minute)) {
      add(.inputMinute(lastInputAt: minute + Self.minute - 1), from: .presence, at: minute)
    }
  }
}
