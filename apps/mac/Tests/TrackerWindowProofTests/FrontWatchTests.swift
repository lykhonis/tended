import Synchronization
import Testing
import TrackerCollect
import TrackerCore

@testable import TrackerWindowProof

private final class FakeFront: WindowSystem {
  private struct State {
    var front: FrontApp?
    var lists = 0
  }

  private let state: Mutex<State>

  init(front: FrontApp?) {
    state = Mutex(State(front: front))
  }

  var listsAsked: Int { state.withLock { $0.lists } }

  func bringInFront(_ app: FrontApp) {
    state.withLock { $0.front = app }
  }

  func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
  func frontApp() -> FrontApp? { state.withLock { $0.front } }

  func webAddressApps() -> [String] {
    state.withLock { $0.lists += 1 }
    return ["dev.example.browser"]
  }

  func window(of app: FrontApp) throws(WindowReadFailure) -> WindowFacts {
    WindowFacts(title: "Tended proof", document: nil, documentKind: nil)
  }
}

private final class Ticks: Sendable {
  private let count = Mutex<Int64>(0)

  func next() -> Int64 {
    count.withLock {
      $0 += 1
      return $0
    }
  }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct FrontWatchTests {
  private static let first = app(41, "first")
  private static let second = app(42, "second")

  private static func app(_ processID: Int32, _ name: String) -> FrontApp {
    FrontApp(
      processID: processID, bundleID: "dev.example.\(name)", name: name, declaresWebAddresses: false,
      manifestParent: nil, startAddress: nil)
  }

  private let events = Events()
  private let slow: SlowReads
  private let front = FakeFront(front: FrontWatchTests.first)
  private let watch: FrontWatch

  init() {
    let slow = SlowReads(events: events)
    let events = events
    let ticks = Ticks()
    let front = front
    let guardian = ReadingGuard(processes: FakeProcesses([41: 100, 42: 100]).table)
    let windows = InventedWindows(folder: "/sample/invented", names: ["Tended proof"], form: .oneName)
    guardian.enter(41, startedAt: 100, showing: windows)
    guardian.enter(42, startedAt: 100, showing: windows)
    self.slow = slow
    watch = FrontWatch(
      windows: front, guardian: guardian,
      now: {
        events.add("now")
        return ticks.next()
      },
      read: { app, _ in await slow.read(app) })
  }

  private func settle() async {
    for _ in 0..<200 { await Task.yield() }
  }

  private func appNames(_ sights: [Sight]) -> [String?] {
    sights.map { sight in
      guard case .reading(let reading) = sight.reading.timed.content else { return nil }
      return reading.appName
    }
  }

  @Test func aLookWaitsForTheReadingAskedBeforeItAndTakesTheAppWhenItsTurnComes() async throws {
    let firstLook = Task { await watch.look() }
    await slow.untilStarted(1)
    front.bringInFront(Self.second)
    let told = Task { await watch.look(isTold: true) }
    let asked = Task { await watch.look() }
    await settle()
    #expect(await slow.started == [41])

    await slow.letGoOfNext()
    await slow.untilStarted(2)
    #expect(await slow.started == [41, 42])
    await slow.letGoOfNext()
    await slow.untilStarted(3)
    await slow.letGoOfNext()

    let sights = [await firstLook.value, await told.value, await asked.value]
    #expect(appNames(sights) == ["first", "second", "second"])
    #expect(sights.map(\.isTold) == [false, true, false])
    #expect(
      events.all == [
        "now", "start 41", "end 41", "now", "now", "start 42", "end 42", "now", "now", "start 42", "end 42", "now",
      ])
    #expect(sights.map(\.reading.timed.at) == [1, 3, 5])
    #expect(sights.map(\.ended) == [2, 4, 6])
    #expect(appNames(await watch.sightsOfPart) == ["first", "second", "second"])
  }

  @Test func looksAskedTogetherAreServedInTheOrderTheyWereAskedEachAfterTheOneBefore() async throws {
    let looks = (0..<3).map { _ in Task { await watch.look() } }
    for turn in 1...3 {
      await slow.untilStarted(turn)
      await settle()
      #expect(await slow.started.count == turn)
      await slow.letGoOfNext()
    }
    var times: [Int64] = []
    for look in looks { times.append(await look.value.reading.timed.at) }
    #expect(times == [1, 3, 5])
    #expect(events.all == Array(repeating: ["now", "start 41", "end 41", "now"], count: 3).flatMap(\.self))
  }

  @Test func theEndOfAPartWaitsForTheReadingThatRuns() async throws {
    let look = Task { await watch.look() }
    await slow.untilStarted(1)
    let finished = Mutex<Set<String>>([])
    let sightsOfPart = Task {
      let sights = await watch.sightsOfPart
      finished.withLock { _ = $0.insert("sights") }
      return sights
    }
    let beginning = Task {
      await watch.beginPart()
      finished.withLock { _ = $0.insert("begin") }
    }
    await settle()
    #expect(finished.withLock { $0 }.isEmpty)

    await slow.letGoOfNext()
    #expect(appNames(await sightsOfPart.value) == ["first"])
    await beginning.value
    _ = await look.value
    #expect(await watch.sightsOfPart.isEmpty)
    #expect(await watch.count == 1)
  }

  @Test func theCountHoldsTheReadingThatRuns() async throws {
    let look = Task { await watch.look() }
    await slow.untilStarted(1)
    let finished = Mutex(false)
    let count = Task {
      let count = await watch.count
      finished.withLock { $0 = true }
      return count
    }
    await settle()
    #expect(!finished.withLock { $0 })
    await slow.letGoOfNext()
    #expect(await count.value == 1)
    _ = await look.value
  }

  @Test func aLookAskedAfterTheEndOfAPartBelongsToTheNextPart() async throws {
    let look = Task { await watch.look() }
    await slow.untilStarted(1)
    let beginning = Task { await watch.beginPart() }
    let next = Task { await watch.look() }
    await settle()
    await slow.letGoOfNext()
    await slow.untilStarted(2)
    await slow.letGoOfNext()
    await beginning.value
    _ = await look.value
    _ = await next.value
    #expect(appNames(await watch.sightsOfPart) == ["first"])
    #expect(await watch.count == 2)
  }

  @Test func theReaderThatIsPutBackRemembersTheListOfTheSystem() async throws {
    let front = FakeFront(front: Self.first)
    let guardian = ReadingGuard(processes: FakeProcesses([41: 100]).table)
    guardian.enter(
      41, startedAt: 100, showing: InventedWindows(folder: "/sample/invented", names: ["Tended proof"], form: .oneName))
    let watch = FrontWatch(windows: front, guardian: guardian, now: { 1 }, read: Sight.read)
    await watch.look()
    await watch.look()
    #expect(front.listsAsked == 1)
  }
}

private actor SlowTabs: TabReading {
  nonisolated let browser = "com.google.Chrome"
  private let events: Events
  private let started: AsyncStream<Void>.Continuation
  private var held: CheckedContinuation<Void, Never>?
  private var turn = 0

  init(events: Events, started: AsyncStream<Void>.Continuation) {
    self.events = events
    self.started = started
  }

  func activeTab(processID: Int32) async -> TabAnswer {
    turn += 1
    let turn = turn
    events.add("start \(turn)")
    if turn == 1 {
      await withCheckedContinuation { continuation in
        held = continuation
        started.finish()
      }
    }
    events.add("end \(turn)")
    return turn == 1 ? .tab(address: ProofPages.start.address, title: nil) : .privateWindow
  }

  func letGo() { held?.resume() }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct FrontWatchTabTests {
  @Test func thePrivateWindowThatComesInFrontDuringAReadingIsTheLastSight() async {
    let events = Events()
    let (started, continuation) = AsyncStream.makeStream(of: Void.self)
    let tabs = SlowTabs(events: events, started: continuation)
    let guardian = ReadingGuard(processes: FakeProcesses([41: 100]).table)
    guardian.enter(
      41, startedAt: 100,
      showing: InventedWindows(folder: "/sample", names: [], form: .oneName, pages: ProofPages.all))
    let front = FakeFront(
      front: FrontApp(
        processID: 41, bundleID: "com.google.Chrome", name: "Google Chrome", declaresWebAddresses: true,
        manifestParent: nil, startAddress: nil))
    let watch = FrontWatch(windows: front, tabs: [tabs], guardian: guardian, now: { 1 }, read: Sight.read)
    let first = Task { await watch.look() }
    for await _ in started {}
    let told = Task { await watch.look(isTold: true) }
    for _ in 0..<200 { await Task.yield() }
    #expect(events.all == ["start 1"])
    await tabs.letGo()
    _ = await first.value
    _ = await told.value
    #expect(events.all == ["start 1", "end 1", "start 2", "end 2"])
    let sights = await watch.sightsOfPart
    #expect(sights.first?.window?.address?.host == "allowed.localhost")
    #expect(sights.last?.front == .withheld)
  }
}
