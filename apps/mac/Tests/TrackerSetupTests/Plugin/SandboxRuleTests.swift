import Testing
import TrackerSetup

@Suite struct SandboxRuleTests {
  @Test(arguments: [(false, false, true), (false, true, true), (true, false, false), (true, true, true)])
  func onlyADebugBuildOutsideTheSeparateOpencodeMayChangeNothing(isDebug: Bool, isInSandbox: Bool, isAllowed: Bool) {
    #expect(SandboxRule.allowsChanging(isDebug: isDebug, isInSandbox: isInSandbox) == isAllowed)
  }
}
