import Dispatch
import Synchronization
import Testing
import TrackerCollect

@testable import TrackerWindowProof

@Suite(.timeLimit(.minutes(1))) struct ChromeDriverTests {
  private static let commands: [ChromeCommand] = [
    .makeWindow(.normal), .makeWindow(.incognito), .makeTab(window: "7", address: "http://one.example/"),
    .load("http://one.example/", tab: "70", window: "7"), .show(tab: "70", window: "7"), .closeWindow("7"),
  ]

  private static func driver(
    mayRead: Bool = true, ask: @escaping ChromeDriver.Ask = { _ in .allowed },
    answer: @escaping @Sendable (ChromeEvent) -> Result<AppleEventAnswer, AppleEventFailure>
  ) -> ChromeDriver {
    let start = ContinuousClock.now
    return ChromeDriver(
      sender: AppleEventSender(
        requests: ProcessRequests(mayRead: { _ in mayRead }, now: { start }, after: { _, _ in }),
        deliver: { event, processID, _ in
          #expect(processID == 41)
          return answer(event)
        }), questions: ProcessRequests(mayRead: { _ in true }, now: { start }, after: { _, _ in }), ask: ask)
  }

  @Test func eachCommandIsOneEventAndNoneRunsAScriptOrQuits() async {
    let events = Mutex<[ChromeEvent]>([])
    let driver = Self.driver { event in
      events.withLock { $0.append(event) }
      return .success(.nothing)
    }
    for command in Self.commands { #expect(await driver.perform(command, in: 41) == .success(nil)) }
    let sent = events.withLock { $0 }
    #expect(
      sent == [
        .makeWindow(mode: "normal"), .makeWindow(mode: "incognito"),
        .makeTab(window: "7", address: "http://one.example/"),
        .set(.address, of: .tab(id: "70", window: "7"), to: .text("http://one.example/")),
        .set(.activeTab, of: .window(id: "7"), to: .object(.tab(id: "70", window: "7"))), .close(.window(id: "7")),
      ])
    #expect(Set(sent.map(\.name)) == [.make, .set, .close])
  }

  @Test func whatIsMadeIsNamedByItsIdentifier() async {
    let driver = Self.driver { _ in .success(.object(id: "7")) }
    #expect(await driver.perform(.makeWindow(.normal), in: 41) == .success("7"))
  }

  @Test func aProcessThatMayNotBeReadGetsNoCommand() async {
    let driver = Self.driver(mayRead: false) { _ in
      Issue.record("It was sent")
      return .success(.nothing)
    }
    for command in Self.commands { #expect(await driver.perform(command, in: 41) == .failure(.notAllowed)) }
  }

  @Test func anErrorIsGiven() async {
    let driver = Self.driver { _ in .failure(.notPermitted) }
    #expect(await driver.perform(.closeWindow("7"), in: 41) == .failure(.notPermitted))
  }

  @Test(arguments: [AutomationAnswer.allowed, .refused, .unclear(-600)])
  func theAnswerToThePermissionIsGiven(answer: AutomationAnswer) async {
    let driver = Self.driver(ask: { _ in answer }, answer: { _ in .success(.nothing) })
    #expect(await driver.automation(for: 41) == answer)
  }

  @Test func aStoppedRunWaitsForNoAnswerToThePermission() async {
    let gate = DispatchSemaphore(value: 0)
    let (asked, continuation) = AsyncStream.makeStream(of: Void.self)
    let ask: ChromeDriver.Ask = { _ in
      continuation.finish()
      gate.wait()
      return .allowed
    }
    let driver = Self.driver(ask: ask) { _ in .success(.nothing) }
    let waiting = Task { await driver.automation(for: 41) }
    for await _ in asked {}
    waiting.cancel()
    #expect(await waiting.value == .notAnswered)
    gate.signal()
  }
}
