import Foundation
import TrackerCore
import TrackerReport

struct EffectBlock: Equatable {
  enum Action: Equatable { case assign, cancel, undo }

  enum Content: Equatable {
    case nothing, placeholder, assigned
    case effect(EffectSummary)
  }

  let title: String?
  let banner: Explanation?
  let content: Content
  let progress: String?
  let actions: [Action]
  let primary: Action?

  init(
    _ state: AssignEffect.State, failure: Explanation? = nil, isAssignPrimary: Bool = true,
    locale: Locale = .autoupdatingCurrent
  ) {
    title = state.asked.map { SessionItem.title($0.sessionTitle) }
    banner = failure ?? state.refusal.map { Explanation(text: $0.words) }
    (content, progress, actions) =
      switch state {
      case .idle: (.nothing, nil, [])
      case .loading: (.placeholder, nil, [])
      case .ready(_, let effect): (.effect(EffectSummary(effect, locale: locale)), nil, [.assign, .cancel])
      case .storing(_, let effect): (.effect(EffectSummary(effect, locale: locale)), "Assigning", [])
      case .assigned: (.assigned, nil, [.undo])
      case .reverting: (.assigned, "Undoing", [])
      case .refused: (.nothing, nil, [.cancel])
      }
    primary = isAssignPrimary && actions.contains(.assign) ? .assign : nil
  }
}

extension EffectBlock.Action {
  var title: String {
    switch self {
    case .assign: "Assign"
    case .cancel: "Cancel"
    case .undo: "Undo"
    }
  }
}

extension AssignEffect.State {
  var asked: AssignEffect.Asked? {
    switch self {
    case .idle: nil
    case .loading(let asked), .ready(let asked, _), .storing(let asked, _), .assigned(let asked), .reverting(let asked),
      .refused(let asked, _):
      asked
    }
  }

  fileprivate var refusal: AssignEffect.Refusal? {
    switch self {
    case .refused(_, let refusal): refusal
    case .idle, .loading, .ready, .storing, .assigned, .reverting: nil
    }
  }
}

extension AssignEffect.Refusal {
  fileprivate var words: String {
    switch self {
    case .correctionsChanged: "Assignments changed after this was shown. Nothing was stored."
    case .configChanged: "The configuration changed after this was shown. Nothing was stored."
    }
  }
}

struct EffectSummary: Equatable {
  let rows: [EffectRow]
  let withoutClient: EffectWithoutClient?
  let changesNothing: Bool
}

struct EffectWithoutClient: Equatable {
  let day: String
  let figures: [EffectFigure]

  var changes: Bool { figures.contains(where: \.changes) }
}

struct EffectRow: Equatable, Identifiable {
  struct ID: Hashable {
    let day: LocalDay
    let clientID: String
    let projectID: String?
  }

  let id: ID
  let name: String
  let day: String
  let hours: [EffectFigure]
  let isInSavedReport: Bool

  var hoursChange: Bool { hours.contains(where: \.changes) }
}

struct EffectFigure: Equatable {
  let who: String
  let before: String
  let after: String
  var unit = ""

  var changes: Bool { before != after }
  var text: String { changes ? "\(who) \(before) → \(after)\(unit)" : "\(who) \(after)\(unit)" }
  var spoken: String { changes ? "\(who), \(before) before, \(after)\(unit) after" : text }
}

extension EffectSummary {
  static let placeholder = EffectSummary(
    rows: [
      EffectRow(
        id: .init(day: "", clientID: "", projectID: nil), name: "The name of a client", day: "1 Jan 2026",
        hours: EffectFigure.both(own: ("0.00", "1.00"), agents: ("0.00", "1.00")), isInSavedReport: false)
    ],
    withoutClient: EffectWithoutClient(
      day: "1 Jan 2026", figures: EffectFigure.both(own: ("1m", "0m"), agents: ("1m", "0m"))),
    changesNothing: false)

  init(_ effect: AssignEffect.Effect, locale: Locale = .autoupdatingCurrent) {
    self.init(
      rows: effect.lines.map { EffectRow($0, locale: locale) },
      withoutClient: EffectWithoutClient(effect.unassigned, locale: locale),
      changesNothing: effect.changesNothing)
  }
}

extension EffectWithoutClient {
  fileprivate init?(_ differences: [UnassignedDifference], locale: Locale) {
    guard let first = differences.first, let last = differences.last else { return nil }
    let length = { PlaceWords.length(seconds: $0, locale: locale) }
    let words = { (day: LocalDay) in DayText.words(day, locale: locale) ?? day }
    let (before, after) = (differences.before, differences.after)
    self.init(
      day: first.day == last.day ? words(first.day) : "\(words(first.day)) – \(words(last.day))",
      figures: EffectFigure.both(
        own: (length(before.attentionSeconds), length(after.attentionSeconds)),
        agents: (length(before.agentSeconds), length(after.agentSeconds))))
  }
}

extension EffectRow {
  fileprivate init(_ line: AssignEffect.Line, locale: Locale) {
    let difference = line.difference
    let hours = { HoursText.words($0 ?? 0, locale: locale) }
    self.init(
      id: ID(day: difference.day, clientID: difference.clientID, projectID: difference.projectID),
      name: ClientWords.name(client: line.client, project: line.project),
      day: DayText.words(difference.day, locale: locale) ?? difference.day,
      hours: EffectFigure.both(
        own: (hours(difference.before?.attentionHours), hours(difference.after?.attentionHours)),
        agents: (hours(difference.before?.agentHours), hours(difference.after?.agentHours)), unit: "\u{A0}h"),
      isInSavedReport: line.isInSavedReport)
  }
}

extension EffectFigure {
  fileprivate static func both(
    own: (before: String, after: String), agents: (before: String, after: String), unit: String = ""
  ) -> [EffectFigure] {
    [
      EffectFigure(who: PlaceWords.you, before: own.before, after: own.after, unit: unit),
      EffectFigure(who: PlaceWords.agents, before: agents.before, after: agents.after, unit: unit),
    ]
  }
}
