import Foundation
import TrackerCore

/// Prompts that came while the run before them had no end in the history, and the runs they followed.
struct OpenRuns: Equatable {
  let prompts: Int
  let runs: Int
  /// What the runs are counted with, each on its own, for clients.
  let hours: Double
}

extension OpenRuns {
  init(_ prompts: [PromptInOpenRun], agentRuns: [AgentRun]) {
    let starts = Set(prompts.map(\.runStartID))
    let counted = agentRuns.filter { run in
      guard case .client = run.target else { return false }
      return !run.automation && !starts.isDisjoint(with: run.evidence)
    }
    self.init(prompts: prompts.count, runs: starts.count, hours: counted.reduce(0) { $0 + $1.range.hours })
  }
}

struct PromptInOpenRun {
  let sessionID: String
  let at: Int64
  let runStartID: String
  /// When the run started, or the prompt before this one in it.
  private let lastFactAt: Int64

  /// Takes the observations in their order.
  static func all(in observations: [Observation]) -> [PromptInOpenRun] {
    Dictionary(grouping: observations, by: \.sessionID).flatMap { sessionID, facts -> [PromptInOpenRun] in
      guard let sessionID else { return [] }
      var open: (startID: String, lastFactAt: Int64)?
      return facts.compactMap { fact in
        switch fact.data.kind {
        case .runStarted: open = (fact.id, fact.at)
        case .runEnded: open = nil
        case .promptSent:
          guard let run = open else { return nil }
          open = (run.startID, fact.at)
          return PromptInOpenRun(
            sessionID: sessionID, at: fact.at, runStartID: run.startID, lastFactAt: run.lastFactAt)
        default: break
        }
        return nil
      }
    }
  }

  /// Whether the agent had shown no work for longer than a recorded run is trusted without a sign of life. `steps` are
  /// those of the session.
  func followsSilence(steps: [TimeRange]) -> Bool {
    let lastSign = steps.filter { $0.start <= at }.map { min($0.end, at) }.max() ?? lastFactAt
    return at - max(lastSign, lastFactAt) > Int64(SignOfLife.timeoutSeconds) * 1000
  }
}

/// A time in which the agent worked. The import does not need it, so it stores nothing of it.
struct AgentStep: Decodable {
  private struct Time: Decodable {
    let created: Int64
    let completed: Int64?
  }

  private let time: Time

  var range: TimeRange { TimeRange(start: time.created, end: time.completed ?? time.created) }
}
