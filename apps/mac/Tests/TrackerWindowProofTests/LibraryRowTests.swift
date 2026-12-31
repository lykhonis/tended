import Testing

@testable import TrackerWindowProof

@Suite struct LibraryRowTests {
  private func result(
    control: ProbeAnswer = .notLoaded, named: ProbeAnswer = .notLoaded, signature: CodeSignature = .hardened,
    isAdHoc: Bool = false
  ) -> (result: RowResult, probes: [Bool]) {
    let system = FakeSystem(allowedAfter: nil, signature: signature, answers: [false: control, true: named])
    let certificate = isAdHoc ? nil : Certificate(name: "Sample Signing", hash: "AA11")
    let bundle = SignedBundle(build: "b1", identifier: "dev.example.proof", certificate: certificate)
    return (LibraryRow(bundle: bundle, system: system.system).run(), system.probes)
  }

  @Test(arguments: [false, true])
  func aLibraryThatIsLoadedNeitherTimePasses(isAdHoc: Bool) {
    let (result, probes) = result(isAdHoc: isAdHoc)
    #expect(result.outcome == .passed)
    #expect(result.seen.contains("Sample integrity status"))
    #expect(probes == [false, true])
  }

  @Test func aLibraryThatTheEnvironmentBringsInFails() {
    let (result, _) = result(named: .loaded)
    #expect(result.outcome == .failed)
    #expect(result.seen.contains("Sample integrity status"))
  }

  @Test(arguments: [ProbeAnswer.loaded, .unclear("Nothing printed")])
  func anAdHocBundleIsAComparisonOnly(named: ProbeAnswer) {
    let (result, _) = result(named: named, isAdHoc: true)
    #expect(result.outcome == .skipped)
    #expect(result.seen.contains("signed ad hoc"))
  }

  @Test func aLibraryThatIsLoadedInTheControlSaysNothing() {
    let (result, probes) = result(control: .loaded, named: .loaded)
    #expect(result.outcome == .skipped)
    #expect(result.seen.contains("control"))
    #expect(probes == [false])
  }

  @Test(
    arguments: [(.unclear("Nothing printed"), .notLoaded), (.notLoaded, .unclear("Nothing printed"))]
      as [(ProbeAnswer, ProbeAnswer)])
  func aStartWithoutAnAnswerFailsAndSaysWhy(control: ProbeAnswer, named: ProbeAnswer) {
    let (result, _) = result(control: control, named: named)
    #expect(result.outcome == .failed)
    #expect(result.seen.contains("Nothing printed"))
  }

  @Test(arguments: [CodeSignature.notHardened, .unreadable(-1)])
  func aBundleThatIsNotHardenedStartsNothing(signature: CodeSignature) {
    let (result, probes) = result(signature: signature)
    #expect(result.outcome == .skipped)
    #expect(result.seen.contains("not hardened"))
    #expect(result.seen.contains("(-1)") == (signature == .unreadable(-1)))
    #expect(probes.isEmpty)
  }
}
