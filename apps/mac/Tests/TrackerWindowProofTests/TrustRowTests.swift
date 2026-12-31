import Testing

@testable import TrackerWindowProof

@Suite struct TrustRowTests {
  @Test(
    arguments: [
      (false, nil, .ask), (true, nil, .rememberFirstTrust), (true, "b1", .awaitRebuild), (true, "b0", .survived),
      (false, "b0", .lost),
      (false, "b1", .lost),
    ] as [(Bool, String?, TrustRow.Step)])
  func theStepFollowsFromTheTrustAndTheFile(isTrusted: Bool, trustedBuild: String?, step: TrustRow.Step) {
    #expect(TrustRow.step(isTrusted: isTrusted, trustedBuild: trustedBuild, build: "b1") == step)
  }
}
