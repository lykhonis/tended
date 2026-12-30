import TrackerCore
import TrackerTestSupport

/// An invented history in which much happens at the same time and little of it in a sensible order.
struct RandomHistory {
  private static let slot: Int64 = 60_000
  private static let slots = 60

  private var generator: SeededGenerator
  private(set) var sessions: [SampleSession] = []

  init(seed: UInt64) {
    generator = SeededGenerator(seed: seed)
    sessions = (0..<integer(1...7)).map { session($0) }
  }

  mutating func integer(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &generator) }
  mutating func chance(_ percent: Int) -> Bool { integer(0...99) < percent }

  private mutating func moment() -> Int64 { time(9) + Int64(integer(0...Self.slots)) * Self.slot }

  mutating func range() -> TimeRange {
    let (one, other) = (moment(), moment())
    return TimeRange(start: min(one, other), end: max(one, other) + (one == other || chance(50) ? 1 : 0))
  }

  private mutating func message(_ session: String, _ number: Int) -> SampleMessage {
    let type = ["user", "user", "synthetic", "idle", "idle"][integer(0...4)]
    // The identifiers do not follow the order of the times.
    return SampleMessage(
      id: "msg_\(session)_\(integer(10...99))\(number)", type: type, at: moment(),
      isAutomation: type == "user" && chance(20))
  }

  private mutating func session(_ number: Int) -> SampleSession {
    let id = "ses_\(number)"
    return SampleSession(
      id: id, parentID: chance(20) ? "ses_0" : nil, title: chance(80) ? "Title \(number)" : nil, isFork: chance(30),
      created: moment(), updated: moment(), messages: (0..<integer(0...14)).map { message(id, $0) })
  }

  /// opencode goes on: a session gets a message, a new title, or both.
  mutating func goOn() {
    let index = integer(0...(sessions.count - 1))
    sessions[index].updated = moment()
    if chance(50) { sessions[index].title = "Title \(integer(10...99))" }
    if chance(70) {
      sessions[index].messages.append(message(sessions[index].id, 100 + sessions[index].messages.count))
    }
  }

  /// What an import of the range must store when nothing was recorded, by the plain words of its rules.
  func expected(_ range: TimeRange) -> [Observation] {
    func isInside(_ at: Int64) -> Bool { at >= range.start && at < range.end }
    return sessions.filter { $0.created < range.end && $0.updated >= range.start }.flatMap { session in
      func fact(_ id: String, _ at: Int64, _ data: ObservationData) -> Observation {
        Observation(id: "imp-\(id)", source: .historyImport, at: at, sessionID: session.id, data: data)
      }
      let own = session.messages.filter { !session.isFork || $0.at >= session.created }
      func previous(_ message: SampleMessage) -> SampleMessage? {
        own.filter { ($0.at, $0.id) < (message.at, message.id) }.max { ($0.at, $0.id) < ($1.at, $1.id) }
      }
      let starts = own.filter { $0.type != "idle" && (previous($0).map { $0.type == "idle" } ?? true) }
      let isOpen = !own.contains { message in
        message.type == "idle" && starts.allSatisfy { ($0.at, $0.id) < (message.at, message.id) }
      }

      var facts = [
        fact(
          "\(session.id)-seen-\(session.updated)", session.updated,
          .sessionSeen(
            SessionFacts(
              directory: session.folder, projectID: "prj_a", parentID: session.parentID, title: session.title,
              createdAt: session.created)))
      ]
      facts += own.filter { $0.type == "user" && isInside($0.at) }.map {
        fact("\($0.id)-prompt.sent", $0.at, .promptSent(messageID: $0.id, automation: $0.isAutomation))
      }
      facts += starts.filter { isInside($0.at) }.map { fact("\($0.id)-run.started", $0.at, .runStarted) }
      facts += own.filter { $0.type == "idle" && isInside($0.at) }.map {
        fact("\($0.id)-run.ended", $0.at, .runEnded(outcome: .unknown))
      }
      if isOpen, let last = starts.map(\.at).max(), last <= session.updated, isInside(session.updated) {
        facts.append(fact("\(session.id)-alive-\(session.updated)", session.updated, .runAlive))
      }
      return facts
    }
  }
}

/// One session as it really went, with what the plugin recorded of it and the messages opencode has of it. The two give
/// the same prompts and runs, at times that differ by seconds, and for a prompt that waited by much more. Only hidden
/// runs, when they are asked for, are missing in the messages in whole or in part.
struct RandomWork {
  static let session = "ses_a"
  static let largestDifference: Int64 = 4000
  private static let minute: Int64 = 60_000

  /// A run that was recorded and that the messages do not show, or do not show the end of.
  private enum HiddenRun: CaseIterable { case startedBySkill, reverted, endNotShown, died, startedBySkillAndDied }

  private var generator: SeededGenerator
  private(set) var runs: [TimeRange] = []
  /// When they were sent.
  private(set) var prompts: [Int64] = []
  private(set) var recorded: [Observation] = []
  private(set) var messages: [SampleMessage] = []

  var opencode: SampleSession {
    SampleSession(id: Self.session, created: time(0), updated: time(23, 59), messages: messages)
  }

  init(seed: UInt64, withHiddenRuns: Bool = false) {
    generator = SeededGenerator(seed: seed)
    var at = time(1)
    var waiting: [(id: String, sent: Int64)] = []
    for number in 0..<integer(2...9) {
      at += waiting.isEmpty ? Int64(integer(1...60)) * Self.minute : 10_000
      let run = TimeRange(start: at, end: at + Int64(integer(10...90)) * Self.minute)
      if withHiddenRuns, waiting.isEmpty, chance(60) {
        addHiddenRun(number, run)
        at = run.end
        continue
      }
      let starting = waiting.isEmpty && chance(80) ? [send("msg_\(number)", at - Int64(integer(1...500)))] : waiting
      waiting = []
      for prompt in starting { message(prompt.id, "user", at + difference()) }
      if starting.isEmpty { message("msg_\(number)", "synthetic", at + difference()) }
      for extra in 0..<integer(0...2) {
        let sent = send("msg_\(number)_\(extra)", at + Int64(integer(1...8)) * Self.minute + Int64(extra))
        if chance(50) { waiting.append(sent) } else { message(sent.id, "user", sent.sent + difference() + 5000) }
      }
      message("msg_\(number)_z", "idle", run.end + difference())
      recorded += Live.run("\(number)", Self.session, from: run.start, to: run.end)
      runs.append(run)
      at = run.end
    }
  }

  private mutating func addHiddenRun(_ number: Int, _ run: TimeRange) {
    let kind = HiddenRun.allCases[integer(0...(HiddenRun.allCases.count - 1))]
    let isDeath = kind == .died || kind == .startedBySkillAndDied
    if [.reverted, .endNotShown, .died].contains(kind) {
      let prompt = send("msg_\(number)", run.start - Int64(integer(1...500)))
      if kind != .reverted { message(prompt.id, "user", run.start + difference()) }
    }
    if kind == .startedBySkill { message("msg_\(number)_z", "idle", run.end + difference()) }
    recorded +=
      isDeath
      ? Live.runWithoutEnd("\(number)", Self.session, from: run.start, lastSign: run.end)
      : Live.run("\(number)", Self.session, from: run.start, to: run.end)
    runs.append(run)
  }

  mutating func integer(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &generator) }
  mutating func chance(_ percent: Int) -> Bool { integer(0...99) < percent }

  private mutating func difference() -> Int64 {
    chance(30) ? 0 : Int64(integer(-Int(Self.largestDifference)...Int(Self.largestDifference)))
  }

  private mutating func send(_ id: String, _ at: Int64) -> (id: String, sent: Int64) {
    prompts.append(at)
    recorded.append(Live.prompt(id, Self.session, at))
    return (id, at)
  }

  private mutating func message(_ id: String, _ type: String, _ at: Int64) {
    messages.append(SampleMessage(id: id, type: type, at: at))
  }

  /// Mostly within seconds of the start or end of a run or of a prompt.
  mutating func moment() -> Int64 {
    let known = runs.flatMap { [$0.start, $0.end] } + prompts
    guard chance(75), let near = known.randomElement(using: &generator) else {
      return time(1) + Int64(integer(0...(22 * 60))) * Self.minute
    }
    return near + Int64(integer(-5000...5000))
  }

  mutating func range() -> TimeRange {
    let (one, other) = (moment(), moment())
    return TimeRange(start: min(one, other), end: max(one, other) + 1)
  }

  mutating func forget(_ gap: TimeRange) {
    recorded.removeAll { gap.start <= $0.at && $0.at < gap.end }
  }
}
