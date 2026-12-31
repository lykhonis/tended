#if DEBUG
  import Foundation
  import TrackerCore

  enum EffectSample {
    static let asked = asked(title: "Tidy up the tools")
    static let one = effect(of: 1)
    static let many = effect(of: 9)
    static let unchanged = AssignEffect.Effect(
      lines: [], unassignedBefore: UnassignedTime(attentionSeconds: 3900, agentSeconds: 0),
      unassignedAfter: UnassignedTime(attentionSeconds: 3900, agentSeconds: 0))
    static let notCalculated = Explanation(
      text: "The effect could not be calculated.", technical: "database is locked")
    static let failure = Explanation(
      text: "The assignment could not be stored.", technical: "database is locked")

    static func asked(title: String?) -> AssignEffect.Asked {
      AssignEffect.Asked(
        correction: Correction(
          id: "cor-1", kind: .assign, sessionID: "ses-tools", startAt: nil, endAt: nil, clientID: "client-a",
          projectID: "website", createdAt: 1, revertedAt: nil),
        sessionTitle: title)
    }

    static func effect(of days: Int) -> AssignEffect.Effect {
      AssignEffect.Effect(
        lines: (0..<days).map { place in
          line(
            on: "2026-01-\(place + 10)", project: place.isMultiple(of: 2) ? "Website" : nil,
            before: place == 0 ? nil : (1.25, 0.5), after: (2.75, 1), isInSavedReport: place == 1)
        },
        unassignedBefore: UnassignedTime(attentionSeconds: 9900, agentSeconds: 4500),
        unassignedAfter: UnassignedTime(attentionSeconds: 4500, agentSeconds: 0))
    }

    static func line(
      on day: LocalDay, project: String? = nil, before: (own: Decimal, agent: Decimal)?,
      after: (own: Decimal, agent: Decimal)?, isInSavedReport: Bool = false
    ) -> AssignEffect.Line {
      let reportLine = { (hours: (own: Decimal, agent: Decimal)) in
        ReportLine(
          day: day, clientID: "client-a", projectID: project, attentionSeconds: 0, attendedWaitSeconds: 0,
          agentSeconds: 0, estimatedAttentionSeconds: 0, estimatedAgentSeconds: 0, attentionHours: hours.own,
          agentHours: hours.agent, attentionAmount: nil, agentAmount: nil, rows: [], sessionTitles: [], segments: [])
      }
      return AssignEffect.Line(
        difference: LineDifference(
          day: day, clientID: "client-a", projectID: project, before: before.map(reportLine),
          after: after.map(reportLine)),
        client: "Client A", project: project, isInSavedReport: isInSavedReport)
    }
  }
#endif
