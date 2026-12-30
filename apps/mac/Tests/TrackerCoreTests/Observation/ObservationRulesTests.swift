import Testing
import TrackerCore

@Suite struct ObservationRulesTests {
  @Test func onlyWhatTheOwnerOrAnAgentDoesMeansActivity() {
    #expect(
      Set(ObservationKind.allCases.filter(\.meansActivity)) == [
        .promptSent, .runStarted, .runAlive, .runEnded, .responseFinished, .ownerAsked, .ownerAnswered, .resultViewed,
        .viewAlive, .inputMinute,
      ])
  }

  @Test func everySamplePasses() {
    for sample in SampleObservations.all {
      #expect(throws: Never.self, "\(sample.id)") { try sample.validate() }
    }
  }

  @Test func aSessionSeenNeedsAFact() {
    let observation = Observation(
      id: "id-1", source: .server, at: 1, sessionID: "ses_sample", data: .sessionSeen(SessionFacts()))
    #expect(throws: ObservationProblem.noSessionFact) { try observation.validate() }
  }

  @Test func aKindComesOnlyFromItsSources() {
    let observation = Observation(id: "id-1", source: .manual, at: 1, sessionID: "ses_sample", data: .runStarted)
    #expect(throws: ObservationProblem.sourceDoesNotGiveKind) { try observation.validate() }
  }

  @Test func aKindThatConcernsASessionNeedsOne() {
    let observation = Observation(id: "id-1", source: .server, at: 1, sessionID: nil, data: .runStarted)
    #expect(throws: ObservationProblem.missingSession) { try observation.validate() }
  }

  @Test(arguments: [0, 253_402_300_799_999] as [Int64])
  func aTimeAtALimitPasses(time: Int64) {
    for observation in SampleObservations.withEachTime(time) {
      #expect(throws: Never.self, "\(observation.kind)") { try observation.validate() }
    }
  }

  @Test(arguments: [-1, 253_402_300_800_000, .min, .max] as [Int64])
  func aTimePastALimitFails(time: Int64) {
    for observation in SampleObservations.withEachTime(time) {
      #expect(throws: ObservationProblem.timeOutOfRange, "\(observation.kind)") { try observation.validate() }
    }
  }

  @Test(arguments: [0, 1_000_000_000])
  func aCountAtALimitPasses(count: Int) {
    for observation in SampleObservations.withEachCount(count) {
      #expect(throws: Never.self, "\(observation.kind)") { try observation.validate() }
    }
  }

  @Test(arguments: [-1, 1_000_000_001, .min, .max])
  func aCountPastALimitFails(count: Int) {
    for observation in SampleObservations.withEachCount(count) {
      #expect(throws: ObservationProblem.countOutOfRange, "\(observation.kind)") { try observation.validate() }
    }
  }
}
