import Testing
import TrackerCore

private let topLevel = ["ses_sample": "ses_sample"]
private let child = ["ses_sample": "ses_parent"]

@Suite struct OwnerActionTests {
  @Test func anOwnerPromptIsSentByHandInATopLevelSession() {
    #expect(observation(.promptSent(messageID: "m", automation: false)).isOwnerPrompt(inTopLevelSession: true))
    #expect(!observation(.promptSent(messageID: "m", automation: false)).isOwnerPrompt(inTopLevelSession: false))
    #expect(!observation(.promptSent(messageID: "m", automation: true)).isOwnerPrompt(inTopLevelSession: true))
    #expect(!observation(.runStarted).isOwnerPrompt(inTopLevelSession: true))
  }

  @Test(arguments: [topLevel, child])
  func anAnswerAndAViewedResultAreOwnerActionsInAnySession(sessions: [String: String]) {
    let answer = observation(.ownerAnswered(requestID: "r", type: .form))
    #expect(answer.ownerActionSessionID(topLevelIDs: sessions) == "ses_sample")
    #expect(observation(.resultViewed(finishedAt: 1)).ownerActionSessionID(topLevelIDs: sessions) == "ses_sample")
  }

  @Test func ofThePromptsOnlyAnOwnerPromptIsAnOwnerAction() {
    let byHand = observation(.promptSent(messageID: "m", automation: false))
    #expect(byHand.ownerActionSessionID(topLevelIDs: topLevel) == "ses_sample")
    #expect(byHand.ownerActionSessionID(topLevelIDs: child) == nil)
    #expect(
      observation(.promptSent(messageID: "m", automation: true)).ownerActionSessionID(topLevelIDs: topLevel) == nil)
  }

  @Test func aPromptInAnUnknownSessionIsNoOwnerAction() {
    let byHand = observation(.promptSent(messageID: "m", automation: false))
    #expect(byHand.ownerActionSessionID(topLevelIDs: [:]) == nil)
    #expect(byHand.ownerActionSessionID(topLevelIDs: ["ses_other": "ses_other"]) == nil)
  }

  @Test(arguments: [topLevel, child, [:]])
  func anObservationWithoutASessionIsNoOwnerAction(sessions: [String: String]) {
    let samples = [
      Observation(
        id: "id-1", source: .server, at: 1, sessionID: nil, data: .promptSent(messageID: "m", automation: false)),
      Observation(
        id: "id-2", source: .server, at: 1, sessionID: nil, data: .ownerAnswered(requestID: "r", type: .form)),
      Observation(id: "id-3", source: .server, at: 1, sessionID: nil, data: .resultViewed(finishedAt: 1)),
    ]
    for sample in samples { #expect(sample.ownerActionSessionID(topLevelIDs: sessions) == nil, "\(sample.kind)") }
  }

  @Test func nothingElseIsAnOwnerAction() {
    let actions: Set = ["prompt.sent", "owner.answered", "result.viewed"]
    for sample in SampleObservations.all where !actions.contains(sample.kind) {
      let topLevelIDs = sample.sessionID.map { [$0: $0] } ?? [:]
      #expect(sample.ownerActionSessionID(topLevelIDs: topLevelIDs) == nil, "\(sample.kind)")
    }
  }

  private func observation(_ data: ObservationData) -> Observation {
    Observation(id: "id-1", source: .server, at: 1, sessionID: "ses_sample", data: data)
  }
}
