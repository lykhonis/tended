import Testing

@testable import TrackerApp

@MainActor @Suite struct ConfigStartTests {
  private let config = FakeConfigService()

  @Test func aStartThatFailsSaysWhyUntilOneSucceeds() async {
    let start = ConfigStart(service: config)
    #expect(start.failure == nil)
    config.set { $0.start = { throw SampleError("the folder cannot be written") } }
    await start.start()
    #expect(
      start.failure
        == Explanation(text: "The configuration could not be loaded.", technical: "the folder cannot be written"))
    config.set { $0.start = {} }
    await start.start()
    #expect(start.failure == nil)
    #expect(config.calls == [.start, .start])
  }

  @Test func aStartThatFailsIsReported() async {
    let reported = SharedValue<[SampleError]>([])
    let start = ConfigStart(service: config) { error in
      if let error = error as? SampleError { reported.update { $0.append(error) } }
    }
    config.set { $0.start = { throw SampleError("the folder cannot be written") } }
    await start.start()
    #expect(reported.value == [SampleError("the folder cannot be written")])
  }

  @Test func aStartWhileOneRunsBeginsNoSecondOne() async {
    let isHeld = SharedValue(true)
    config.set { $0.start = { while isHeld.value { try await Task.sleep(for: .milliseconds(5)) } } }
    let start = ConfigStart(service: config)
    let first = Task { await start.start() }
    await until { config.calls == [.start] }
    let second = Task { await start.start() }
    try? await Task.sleep(for: .milliseconds(50))
    #expect(config.calls == [.start])
    isHeld.value = false
    await first.value
    await second.value
    await start.start()
    #expect(config.calls == [.start, .start])
  }

  @Test func aStartThatIsCancelledIsNoFailure() async {
    let start = ConfigStart(service: config)
    config.set { $0.start = { try await Task.sleep(for: .seconds(600)) } }
    let starting = Task { await start.start() }
    await until { config.calls == [.start] }
    starting.cancel()
    await starting.value
    #expect(start.failure == nil)
  }
}
