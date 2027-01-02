import Dispatch
import Synchronization
import Testing
import TrackerCore

@testable import TrackerCollect

private final class FakeChromeAnswers: Sendable {
  private struct State {
    var asked: [ChromeEvent] = []
    var addresses: [String]
  }

  private let mode: String
  private let isLoading: Bool
  private let title: AppleEventAnswer
  private let failure: (step: Int, failure: AppleEventFailure)?
  private let state: Mutex<State>

  init(
    mode: String = "normal", isLoading: Bool = false, title: AppleEventAnswer = .text("Sample title"),
    addresses: [String] = ["https://one.example/", "https://one.example/"],
    failure: (step: Int, failure: AppleEventFailure)? = nil
  ) {
    self.mode = mode
    self.isLoading = isLoading
    self.title = title
    self.failure = failure
    state = Mutex(State(addresses: addresses))
  }

  var asked: [ChromeEvent] { state.withLock { $0.asked } }

  func deliver(_ event: ChromeEvent, to processID: Int32, within limit: Duration) -> Result<
    AppleEventAnswer, AppleEventFailure
  > {
    #expect(processID == 41)
    #expect(limit <= .milliseconds(500))
    return state.withLock { state in
      state.asked.append(event)
      if let failure, failure.step == state.asked.count { return .failure(failure.failure) }
      switch event {
      case .get(.id, of: .frontWindow): return .success(.text("7"))
      case .get(.mode, of: .window(id: "7")): return .success(.text(mode))
      case .get(.id, of: .activeTab(window: "7")): return .success(.text("70"))
      case .get(.address, of: .tab(id: "70", window: "7")): return .success(.text(state.addresses.removeFirst()))
      case .get(.isLoading, of: .tab(id: "70", window: "7")): return .success(.flag(isLoading))
      case .get(.title, of: .tab(id: "70", window: "7")): return .success(title)
      default: return .failure(.reported(0))
      }
    }
  }
}

@Suite(.timeLimit(.minutes(1))) struct ChromeTabReaderTests {
  private static let tab = ChromeObject.tab(id: "70", window: "7")

  private static let order: [ChromeEvent] = [
    .get(.id, of: .frontWindow), .get(.mode, of: .window(id: "7")), .get(.id, of: .activeTab(window: "7")),
    .get(.address, of: tab), .get(.isLoading, of: tab), .get(.title, of: tab), .get(.address, of: tab),
  ]

  private func reader(_ chrome: FakeChromeAnswers, mayRead: @escaping @Sendable (Int32) -> Bool = { _ in true })
    -> ChromeTabReader
  {
    ChromeTabReader(
      sender: AppleEventSender(
        requests: .withStillClock(mayRead: mayRead), deliver: chrome.deliver))
  }

  @Test func theRequestsAreSentInTheirOrderAndTheFrontWindowIsNamedOnce() async {
    let chrome = FakeChromeAnswers()
    #expect(
      await reader(chrome).activeTab(processID: 41) == .tab(address: "https://one.example/", title: "Sample title"))
    #expect(chrome.asked == Self.order)
  }

  @Test(arguments: ["incognito", "", "Normal", "other"])
  func ofAWindowThatIsNotNormalNothingMoreIsAsked(mode: String) async {
    let chrome = FakeChromeAnswers(mode: mode)
    #expect(await reader(chrome).activeTab(processID: 41) == .privateWindow)
    #expect(chrome.asked == Array(Self.order.prefix(2)))
  }

  @Test func aPageThatChangedDuringTheReadingIsUnreadable() async {
    let chrome = FakeChromeAnswers(addresses: ["https://one.example/", "https://two.example/"])
    #expect(await reader(chrome).activeTab(processID: 41) == .unreadable(.changed))
  }

  @Test func aTabThatLoadsHasNoTitle() async {
    let chrome = FakeChromeAnswers(isLoading: true)
    #expect(await reader(chrome).activeTab(processID: 41) == .tab(address: "https://one.example/", title: nil))
  }

  @Test func aTabWithoutATitleHasNone() async {
    let chrome = FakeChromeAnswers(title: .nothing)
    #expect(await reader(chrome).activeTab(processID: 41) == .tab(address: "https://one.example/", title: nil))
  }

  @Test(
    arguments: 1...7,
    [
      (.notPermitted, .noPermission), (.noObject, .noWindow), (.late, .failed), (.reported(-609), .failed),
    ] as [(AppleEventFailure, TabFailure)])
  func anErrorOfAnyStepEndsTheReading(step: Int, given: (failure: AppleEventFailure, expected: TabFailure)) async {
    let chrome = FakeChromeAnswers(failure: (step, given.failure))
    #expect(await reader(chrome).activeTab(processID: 41) == .unreadable(given.expected))
    #expect(chrome.asked == Array(Self.order.prefix(step)))
  }

  @Test(
    arguments: [(.late, 1), (.noObject, 0), (.notPermitted, 0), (.reported(-609), 0)] as [(AppleEventFailure, Int)])
  func onlyAReadingThatRanOutOfTimeIsToldAsLate(failure: AppleEventFailure, times: Int) async {
    let told = Mutex(0)
    let sender = AppleEventSender(
      requests: .withStillClock(), deliver: FakeChromeAnswers(failure: (3, failure)).deliver)
    _ = await ChromeTabReader(sender: sender, onLate: { told.withLock { $0 += 1 } }).activeTab(processID: 41)
    #expect(told.withLock { $0 } == times)
  }

  @Test func aProcessThatMayNotBeReadGetsNoRequest() async {
    let chrome = FakeChromeAnswers()
    #expect(await reader(chrome, mayRead: { _ in false }).activeTab(processID: 41) == .unreadable(.failed))
    #expect(chrome.asked.isEmpty)
  }

  @Test(arguments: 1...6)
  func theQuestionIsAskedBeforeEachRequest(allowed: Int) async {
    let chrome = FakeChromeAnswers()
    let left = Mutex(allowed)
    let reader = reader(chrome) { _ in
      left.withLock { left in
        left -= 1
        return left >= 0
      }
    }
    #expect(await reader.activeTab(processID: 41) == .unreadable(.failed))
    #expect(chrome.asked == Array(Self.order.prefix(allowed)))
  }

  @Test(arguments: 1...7) func aRequestThatNeverEndsEndsTheReading(step: Int) async {
    let limit = HeldLimit()
    let gate = DispatchSemaphore(value: 0)
    let chrome = FakeChromeAnswers()
    let count = Mutex(0)
    let (hangs, continuation) = AsyncStream.makeStream(of: Void.self)
    let sender = AppleEventSender(
      requests: .withStillClock(after: limit.hold),
      deliver: { event, processID, within in
        let turn = count.withLock { count in
          count += 1
          return count
        }
        if turn == step {
          continuation.finish()
          gate.wait()
        }
        return chrome.deliver(event, to: processID, within: within)
      })
    async let answer = ChromeTabReader(sender: sender).activeTab(processID: 41)
    for await _ in hangs {}
    limit.passAll()
    #expect(await answer == .unreadable(.failed))
    gate.signal()
  }

  @Test func theWholeReadingHasOneLimit() async {
    let start = ContinuousClock.now
    let time = Mutex(start)
    let chrome = FakeChromeAnswers()
    let limits = Mutex<[Duration]>([])
    let sender = AppleEventSender(
      requests: ProcessRequests(mayRead: { _ in true }, now: { time.withLock { $0 } }, after: { _, _ in }),
      deliver: { event, processID, within in
        limits.withLock { $0.append(within) }
        time.withLock { $0 += .milliseconds(200) }
        return chrome.deliver(event, to: processID, within: within)
      })
    #expect(await ChromeTabReader(sender: sender).activeTab(processID: 41) == .unreadable(.failed))
    #expect(limits.withLock { $0 } == [.milliseconds(500), .milliseconds(300), .milliseconds(100)])
  }

  @Test func itReadsTheInstalledChromeOnly() {
    #expect(reader(FakeChromeAnswers()).browser == "com.google.Chrome")
  }
}
