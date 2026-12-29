import Testing
import TrackerCore

@Suite struct OwnerActionTests {
  @Test func anOwnerPromptIsSentByHandInATopLevelSession() {
    #expect(observation(.promptSent(messageID: "m", automation: false)).isOwnerPrompt(inTopLevelSession: true))
    #expect(!observation(.promptSent(messageID: "m", automation: false)).isOwnerPrompt(inTopLevelSession: false))
    #expect(!observation(.promptSent(messageID: "m", automation: true)).isOwnerPrompt(inTopLevelSession: true))
    #expect(!observation(.runStarted).isOwnerPrompt(inTopLevelSession: true))
  }

  @Test(arguments: [true, false])
  func anAnswerAndAViewedResultAreOwnerActionsInAnySession(topLevel: Bool) {
    let answer = observation(.ownerAnswered(requestID: "r", type: .form))
    #expect(answer.isOwnerAction(inTopLevelSession: topLevel))
    #expect(observation(.resultViewed(finishedAt: 1)).isOwnerAction(inTopLevelSession: topLevel))
  }

  @Test func ofThePromptsOnlyAnOwnerPromptIsAnOwnerAction() {
    #expect(observation(.promptSent(messageID: "m", automation: false)).isOwnerAction(inTopLevelSession: true))
    #expect(!observation(.promptSent(messageID: "m", automation: false)).isOwnerAction(inTopLevelSession: false))
    #expect(!observation(.promptSent(messageID: "m", automation: true)).isOwnerAction(inTopLevelSession: true))
  }

  @Test func nothingElseIsAnOwnerAction() {
    let actions: Set = ["prompt.sent", "owner.answered", "result.viewed"]
    for sample in SampleObservations.all where !actions.contains(sample.kind) {
      #expect(!sample.isOwnerAction(inTopLevelSession: true), "\(sample.kind)")
    }
  }

  private func observation(_ data: ObservationData) -> Observation {
    Observation(id: "id-1", source: .server, at: 1, sessionID: "ses_sample", data: data)
  }
}
