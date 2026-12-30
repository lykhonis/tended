/// The session in front, or none, and what says so.
struct InFront {
  let sessionID: String?
  let evidence: [String]
}

/// What puts a session, or none, in front, or takes the actions before it out of front.
private struct Signal {
  /// Its place among all observations.
  let order: Int64
  let range: TimeRange
  /// nil where a terminal says that it has no focus.
  let inFront: InFront?

  /// What the terminals say, from observations in their order.
  static func ofTerminals(in past: [Observation]) -> [Signal] {
    let statements = past.enumerated().compactMap { order, observation in
      observation.terminalID.map { (terminalID: $0, order: Int64(order), said: observation) }
    }
    return Dictionary(grouping: statements, by: \.terminalID).values.flatMap { terminal -> [Signal] in
      var change: Observation?
      return zip(terminal, terminal.dropFirst().map(\.said.at) + [.max]).map { statement, next in
        let said = statement.said
        if said.data.kind == .viewChanged { change = said }
        guard said.saysFocused else {
          return Signal(order: statement.order, range: TimeRange(start: said.at, end: next), inFront: nil)
        }
        let timeout = said.at + Int64(SignOfLife.timeoutSeconds) * 1000
        // A sign of life that says the same as the last change adds nothing to it.
        let source = change.flatMap { $0.saysFocused && $0.sessionID == said.sessionID ? $0 : nil } ?? said
        return Signal(
          order: statement.order, range: TimeRange(start: said.at, end: min(next, timeout)),
          inFront: InFront(sessionID: said.sessionID, evidence: [source.id]))
      }
    }
  }

  static func of(_ action: OwnerAction) -> [Signal] {
    let withRun = TimeRange(start: action.alone.end, end: action.span.end)
    return [(action.alone, action.evidence), (withRun, action.evidenceWithRun)].map { range, evidence in
      Signal(order: action.order, range: range, inFront: InFront(sessionID: action.sessionID, evidence: evidence))
    }
  }
}

extension Stretches<Signal> {
  /// Where several of them are valid at once, the most recent counts.
  fileprivate init(mostRecentOf signals: [Signal]) {
    self.init(signals.sorted { $0.order < $1.order }.map { ($0.range, $0) })
  }
}

extension Stretches<InFront> {
  /// The most recent signal that is still valid: what a focused terminal shows, or an action during its span, as long
  /// as no terminal lost the focus after it.
  ///
  /// `past` is in order, and the actions have their places in it.
  init(inFront past: [Observation], actions: [OwnerAction]) {
    let ofTerminals = Signal.ofTerminals(in: past)
    let losses = ofTerminals.filter { $0.inFront == nil }
    let ofActions = Stretches<Signal>(mostRecentOf: actions.flatMap(Signal.of) + losses).stretches.map {
      range, signal in
      Signal(order: signal.order, range: range, inFront: signal.inFront)
    }
    let signals = (ofTerminals + ofActions).filter { $0.inFront != nil }
    self.init(
      Stretches<Signal>(mostRecentOf: signals).stretches.compactMap { range, signal in
        signal.inFront.map { (range, $0) }
      })
  }
}

extension Observation {
  fileprivate var terminalID: String? {
    switch data {
    case .viewChanged(let instanceID, _), .viewAlive(let instanceID), .viewClosed(let instanceID): instanceID
    default: nil
    }
  }

  /// `unknown` claims nothing, like a terminal without focus.
  fileprivate var saysFocused: Bool {
    switch data {
    case .viewAlive, .viewChanged(_, focus: .focused): true
    default: false
    }
  }
}
