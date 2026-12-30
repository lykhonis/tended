/// What an import stores of one session. Every identifier is made from one of opencode's, so storing it again stores
/// nothing new.
///
/// The import record drops what was recorded of the session's prompts and runs inside the range. A message can have
/// another time than the recorded fact it stands for, so near an end of the range one can lie inside and the other
/// outside. A fact is then taken over as it was recorded, or left to the recorded one, so that it is neither lost nor
/// there twice.
public struct SessionImport {
  private let session: PastSession
  private let range: TimeRange
  /// In order, without the copies a fork began with.
  private let messages: [PastMessage]
  private let runs: [Observation]
  private let recorded: [Observation]
  private let imports: [ImportRecord]

  /// `recorded` holds the stored prompts, starts and ends of runs of this session, at any time. `earlier` are the
  /// imports before this one.
  public init(
    of session: PastSession, messages: [PastMessage], range: TimeRange, recorded: [Observation],
    earlier: [ImportRecord]
  ) {
    self.session = session
    self.range = range
    self.messages = messages.filter { !session.isFork || $0.at >= session.createdAt }
      .sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    runs = Self.runs(of: self.messages, sessionID: session.id)
    self.recorded = recorded.filter { $0.source != .historyImport }.inOrder()
    imports = earlier + [ImportRecord(range: range, sessionIDs: [session.id])]
  }

  public var observations: [Observation] {
    [seen] + prompts + runs.filter { range.contains($0.at) } + takenOver + signsOfLife
  }

  private var seen: Observation {
    Observation(
      "\(session.id)-seen-\(session.updatedAt)", session.id, at: session.updatedAt, .sessionSeen(session.facts))
  }

  // MARK: Prompts

  private var prompts: [Observation] {
    let live = recorded.filter { $0.data.kind == .promptSent }
    let kept = Set(Facts.effective(observations: live, imports: imports).compactMap(\.messageID))
    let dropped = live.filter { range.contains($0.at) && $0.messageID.map(kept.contains) == false }
    let known = kept.union(dropped.compactMap(\.messageID))
    let unknown = messages.filter { $0.type == .user && range.contains($0.at) && !known.contains($0.id) }

    return dropped.compactMap { prompt in
      prompt.messageID.map { Observation(message: $0, session.id, at: prompt.at, prompt.data) }
    }
      + unknown.map { message in
        let data = ObservationData.promptSent(messageID: message.id, automation: message.isAutomation)
        return Observation(message: message.id, session.id, at: message.at, data)
      }
  }

  // MARK: Runs

  private static func runs(of messages: [PastMessage], sessionID: String) -> [Observation] {
    var isRunning = false
    return messages.compactMap { message in
      defer { isRunning = message.type != .idle }
      switch message.type {
      case .idle: return Observation(message: message.id, sessionID, at: message.at, .runEnded(outcome: .unknown))
      case .user, .synthetic:
        return isRunning ? nil : Observation(message: message.id, sessionID, at: message.at, .runStarted)
      }
    }
  }

  /// Recorded facts of runs, each once, also when it is taken for two reasons.
  private var takenOver: [Observation] {
    let taken = Set(runEdges.map(\.id))
    return recorded.filter { taken.contains($0.id) && range.contains($0.at) }
      .map { Observation("\($0.id)-\($0.kind)", session.id, at: $0.at, $0.data) }
  }

  /// The first and the last recorded start or end inside the range, when the message that shows it lies outside.
  private var runEdges: [Observation] {
    let edges = recorded.filter { [.runStarted, .runEnded].contains($0.data.kind) && range.contains($0.at) }
    var taken: [Observation] = []
    if let first = edges.first, let shown = runs.last(where: { $0.at <= first.at }), shown.at < range.start,
      shown.kind == first.kind
    {
      taken.append(first)
    }
    if let last = edges.last, let shown = runs.first(where: { $0.at >= last.at }), shown.at >= range.end,
      shown.kind == last.kind
    {
      taken.append(last)
    }
    return taken
  }

  private var signsOfLife: [Observation] {
    guard let last = runs.last, last.data == .runStarted, last.at <= session.updatedAt,
      range.contains(session.updatedAt)
    else { return [] }
    return [Observation("\(session.id)-alive-\(session.updatedAt)", session.id, at: session.updatedAt, .runAlive)]
  }
}

extension Observation {
  fileprivate init(_ name: String, _ sessionID: String, at: Int64, _ data: ObservationData) {
    self.init(id: "imp-\(name)", source: .historyImport, at: at, sessionID: sessionID, data: data)
  }

  fileprivate init(message: String, _ sessionID: String, at: Int64, _ data: ObservationData) {
    self.init("\(message)-\(data.kind.rawValue)", sessionID, at: at, data)
  }

  fileprivate var messageID: String? {
    guard case .promptSent(let messageID, _) = data else { return nil }
    return messageID
  }
}
