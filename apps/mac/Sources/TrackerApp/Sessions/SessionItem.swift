import Foundation
import TrackerCore

enum SessionSignal: Int {
  case done, running, needsOwner

  func isMoreUrgent(than other: SessionSignal) -> Bool { rawValue > other.rawValue }

  init(_ state: SessionState) {
    self =
      switch state {
      case .running: .running
      case .waiting: .needsOwner
      case .ended: .done
      }
  }
}

enum WorkTime: Equatable {
  case counting(fromStartWithoutBreaks: Date)
  case total(String)
}

struct SessionItem: Equatable, Identifiable {
  let id: String
  let title: String
  let folder: String?
  let path: String?
  let signal: SessionSignal
  let state: String
  let work: WorkTime
  let isLive: Bool
  let bars: [Double]
  let subagents: [SubagentItem]
  let events: [EventItem]

  init(_ session: LiveSession, day: ActivityDay, time: LocalTime) {
    id = session.id
    title = Self.title(session.title)
    path = session.folder
    folder = session.folder.map { URL(filePath: $0).lastPathComponent }
    signal = SessionSignal(session.state)
    isLive = session.state.isLive
    state = session.state.words(time)
    work = WorkTime(session.workedTime, time)
    bars = Ribbon.bars(day.activity(during: session.seenWork))
    subagents = session.subagents.map { SubagentItem($0, time: time) }
    events = session.events.map { EventItem($0, time: time) }
  }

  static func title(_ title: String?) -> String { oneLine(title) ?? "Untitled session" }

  fileprivate static func oneLine(_ title: String?) -> String? {
    let words = title?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return words.flatMap { $0.isEmpty ? nil : $0 }
  }
}

struct SubagentItem: Equatable, Identifiable {
  let id: String
  let title: String
  let signal: SessionSignal
  let state: String
  let work: WorkTime

  fileprivate init(_ subagent: Subagent, time: LocalTime) {
    id = subagent.id
    title = SessionItem.oneLine(subagent.title) ?? "Subagent"
    signal = SessionSignal(subagent.state)
    state = subagent.state.words(time)
    work = WorkTime(subagent.workedTime, time)
  }
}

struct EventItem: Equatable, Identifiable {
  let id: String
  let time: String
  let words: String
  let subagentID: String?
  let subject: String?

  fileprivate init(_ event: SessionEvent, time: LocalTime) {
    id = event.id
    self.time = time.time(event.at)
    if case .subagentStarted(let id, let title) = event.what {
      (subagentID, subject) = (id, SessionItem.oneLine(title))
    } else {
      (subagentID, subject) = (nil, nil)
    }
    switch event.what {
    case .ownerPrompted: words = "You asked"
    case .automationPrompted: words = "An automation asked"
    case .runStarted: words = "Agent started"
    case .runEnded(let outcome): words = outcome.words
    case .ownerAsked(.permission): words = "Asks for your permission"
    case .ownerAsked(.form): words = "Asks you a question"
    case .ownerAnswered: words = "You answered"
    case .subagentStarted: words = "Subagent started"
    }
  }
}

extension WorkTime {
  fileprivate init(_ worked: WorkedTime, _ time: LocalTime) {
    self =
      switch worked {
      case .counting(let start):
        .counting(fromStartWithoutBreaks: Date(timeIntervalSince1970: Double(start) / 1000))
      case .total(let milliseconds): .total(time.duration(milliseconds))
      }
  }
}

extension SessionState {
  fileprivate func words(_ time: LocalTime) -> String {
    switch self {
    case .waiting: "Needs you"
    case .running: "Running"
    case .ended(let at, let outcome): "\(outcome.words) \(time.time(at))"
    }
  }
}

extension RunOutcome {
  fileprivate var words: String {
    switch self {
    case .succeeded: "Finished"
    case .failed: "Failed"
    case .interrupted: "Stopped"
    case .unknown: "Ended"
    }
  }
}
