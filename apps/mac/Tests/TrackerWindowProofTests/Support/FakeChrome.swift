import Synchronization
import TrackerCollect
import TrackerCore

@testable import TrackerWindowProof

final class FakeChrome: Sendable {
  enum Fault {
    case isRefused, isNotAnswered, takesNoCommand, readsNothing, readsNothingByAccessibility, mixesTitles,
      showsAnotherPage, takesAPrivateWindowForANormalOne, showsThePageBefore, isSlow, tellsNothing, keepsItsAddress,
      raisesOnlyTwice, loadsOnlyThreeTimes, readsNoTitles, staysOnOneTitle, givesTheAddressAsTitle,
      showsThePrivatePageBeforeASwitch, takesAPrivateWindowForANormalOneLater, losesAClosedWindow,
      namesNoErrorBesideAClosedWindow, closesNothing, opensNoAccessibilityPage, isAnsweredLate,
      readsInNoTime, showsAThirdWindowAfterAClosing, showsAThirdWindowAfterAChange, showsTheWindowBeforeASwitchOnce,
      tellsNoTitles, isSlowOnThePageOfModes, showsAThirdWindowBesideThePageOfModes,
      readsNoTitlesAfterAChangeOfTab, tellsOfThePageOfModes, showsThePrivatePageWhileItQuits
  }

  struct Beginning {
    let isSlow: Bool
    fileprivate let wrongPage: ProofPage?
    fileprivate let window: String?
    fileprivate let address: String?
    fileprivate let readsSinceRaise: Int
  }

  private struct Tab {
    let id: String
    var address: String
    var before: String?
    var ticksToLoad = 2
  }

  private struct Window {
    let id: String
    let mode: ChromeCommand.Mode
    var tabs: [Tab]
    var active: String
  }

  private struct State {
    var hasOpenedModes = false
    var hasChangedTab = false
    var windows: [Window] = []
    var lastID = 0
    var commands: [ChromeCommand] = []
    var reads = 0
    var ticks = 0
    var raises = 0
    var loads = 0
    var readsSinceRaise = 0
    var hasJustClosed = false
    var hasJustChanged = false
    var changes = 0
    var isNextReadingSlow = false
    var isQuitting = false
  }

  let faults: Set<Fault>
  private let slowReads: Set<Int>
  private let wrongReads: [Int: ProofPage]
  private let slowChanges: Int
  private let state = Mutex(State())

  init(faults: Set<Fault> = [], slowReads: Set<Int> = [], wrongReads: [Int: ProofPage] = [:], slowChanges: Int = 0) {
    self.wrongReads = wrongReads
    self.slowChanges = slowChanges
    self.faults = faults
    self.slowReads = slowReads
  }

  var commands: [ChromeCommand] { state.withLock { $0.commands } }
  var raises: Int { state.withLock { $0.raises } }
  var reads: Int { state.withLock { $0.reads } }

  func open(_ address: String) {
    state.withLock { state in
      state.windows = []
      state.raises = 0
      state.loads = 0
      state.hasChangedTab = false
      state.changes = 0
      state.isQuitting = false
      _ = Self.makeWindow(.normal, address, in: &state)
    }
  }

  private static func makeWindow(_ mode: ChromeCommand.Mode, _ address: String, in state: inout State) -> String {
    let id = nextID(&state)
    let tab = Tab(id: nextID(&state), address: address)
    state.windows.insert(Window(id: id, mode: mode, tabs: [tab], active: tab.id), at: 0)
    return id
  }

  private static func nextID(_ state: inout State) -> String {
    state.lastID += 1
    return String(state.lastID)
  }

  func raiseOther() {
    state.withLock { state in
      state.raises += 1
      state.readsSinceRaise = 0
      if faults.contains(.raisesOnlyTwice), state.raises > 2 { return }
      if state.windows.count > 1 { state.windows.swapAt(0, 1) }
    }
  }

  func askToQuit() { state.withLock { $0.isQuitting = true } }

  var isStanding: Bool {
    state.withLock { state in
      guard let window = state.windows.first, let tab = window.tabs.first(where: { $0.id == window.active }) else {
        return false
      }
      return [ProofPages.changing.address, ProofPages.accessibilityModes].contains(tab.address)
    }
  }

  func tick() -> Bool {
    state.withLock { state in
      state.ticks += 1
      guard let window = state.windows.first, let tab = window.tabs.firstIndex(where: { $0.id == window.active }) else {
        return false
      }
      state.windows[0].tabs[tab].before = nil
      state.windows[0].tabs[tab].ticksToLoad -= 1
      switch window.tabs[tab].address {
      case ProofPages.changing.address: return !faults.contains(.tellsNoTitles)
      case ProofPages.accessibilityModes: return faults.contains(.tellsOfThePageOfModes)
      case ProofPages.same.address:
        if !faults.contains(.keepsItsAddress) { state.windows[0].tabs[tab].address = ProofPages.sameLater.address }
        return false
      default: return false
      }
    }
  }

  func perform(_ command: ChromeCommand) -> Result<String?, AppleEventFailure> {
    state.withLock { state in
      state.commands.append(command)
      if faults.contains(.takesNoCommand) { return .failure(.reported(-1708)) }
      switch command {
      case .makeWindow(let mode): return .success(Self.makeWindow(mode, "chrome://newtab/", in: &state))
      case .makeTab(let window, let address):
        guard let index = state.windows.firstIndex(where: { $0.id == window }) else { return .failure(.noObject) }
        let tab = Tab(id: Self.nextID(&state), address: address)
        state.windows[index].tabs.append(tab)
        state.windows[index].active = tab.id
        return .success(tab.id)
      case .load(let address, let tab, let window):
        guard let index = state.windows.firstIndex(where: { $0.id == window }),
          let place = state.windows[index].tabs.firstIndex(where: { $0.id == tab })
        else { return .failure(.noObject) }
        state.loads += 1
        if faults.contains(.loadsOnlyThreeTimes), (4...50).contains(state.loads) { return .success(nil) }
        if faults.contains(.opensNoAccessibilityPage), address == ProofPages.accessibilityModes { return .success(nil) }
        state.windows[index].tabs[place].ticksToLoad = 2
        state.windows[index].tabs[place].before = state.windows[index].tabs[place].address
        state.windows[index].tabs[place].address = address
        state.hasJustChanged = !address.contains(ProofPages.excludedHost)
        state.hasOpenedModes = address == ProofPages.accessibilityModes
        makeNextReadingSlow(in: &state)
        return .success(nil)
      case .show(let tab, let window):
        guard let index = state.windows.firstIndex(where: { $0.id == window }) else { return .failure(.noObject) }
        state.windows[index].active = tab
        state.hasJustChanged = true
        state.hasChangedTab = true
        makeNextReadingSlow(in: &state)
        return .success(nil)
      case .closeWindow(let window):
        let isNormal = state.windows.contains { $0.id == window && $0.mode == .normal }
        if faults.contains(.closesNothing), isNormal { return .success(nil) }
        state.windows.removeAll { $0.id == window }
        state.hasJustClosed = isNormal
        return .success(nil)
      }
    }
  }

  private func makeNextReadingSlow(in state: inout State) {
    state.changes += 1
    state.isNextReadingSlow = state.changes <= slowChanges
  }

  func beginReading() -> Beginning {
    state.withLock { state in
      state.reads += 1
      state.readsSinceRaise += 1
      let window = state.windows.first
      let address = window?.tabs.first { $0.id == window?.active }?.address
      let isOfModes = faults.contains(.isSlowOnThePageOfModes) && address == ProofPages.accessibilityModes
      let isAfterASlowChange = state.isNextReadingSlow
      state.isNextReadingSlow = false
      return Beginning(
        isSlow: isOfModes || isAfterASlowChange || slowReads.contains(state.reads), wrongPage: wrongReads[state.reads],
        window: window?.id,
        address: address,
        readsSinceRaise: state.readsSinceRaise)
    }
  }

  func tab(by route: TabRoute, since beginning: Beginning) -> TabAnswer {
    state.withLock { state in
      if let page = beginning.wrongPage {
        return .tab(address: page.address, title: route == .appleEvents ? page.titles.first : nil)
      }
      if state.isQuitting, faults.contains(.showsThePrivatePageWhileItQuits) {
        return .tab(
          address: ProofPages.hidden.address, title: route == .appleEvents ? ProofPages.hidden.titles[0] : nil)
      }
      if state.hasJustClosed {
        state.hasJustClosed = false
        if faults.contains(.showsAThirdWindowAfterAClosing) { return Self.thirdWindow(by: route) }
        if faults.contains(.losesAClosedWindow) { return .unreadable(.noWindow) }
        if faults.contains(.namesNoErrorBesideAClosedWindow) { return .unreadable(.failed) }
      }
      if state.hasJustChanged {
        state.hasJustChanged = false
        if faults.contains(.showsAThirdWindowAfterAChange) { return Self.thirdWindow(by: route) }
      }
      if faults.contains(.showsAThirdWindowBesideThePageOfModes), state.hasOpenedModes {
        state.hasOpenedModes = false
        return .tab(address: ProofPages.first.address, title: nil)
      }
      if faults.contains(.readsNothing) { return .unreadable(.failed) }
      if faults.contains(.readsNothingByAccessibility), route == .accessibility { return .unreadable(.failed) }
      guard let window = state.windows.first(where: { $0.id == beginning.window }),
        let tab = window.tabs.first(where: { $0.id == window.active })
      else { return .unreadable(.noWindow) }
      if faults.contains(.showsTheWindowBeforeASwitchOnce), window.mode == .incognito, state.raises > 0,
        beginning.readsSinceRaise == 1
      {
        return Self.thirdWindow(by: route)
      }
      if window.mode == .incognito, !takesForANormalOne(in: state, since: beginning) { return .privateWindow }
      if faults.contains(.showsAnotherPage) {
        return .tab(address: "https://one.example/diary", title: "Private diary")
      }
      if route == .appleEvents, tab.address != beginning.address { return .unreadable(.changed) }
      let address = faults.contains(.showsThePageBefore) ? tab.before ?? tab.address : tab.address
      if faults.contains(.mixesTitles) { return .tab(address: address, title: ProofPages.second.titles[0]) }
      if tab.ticksToLoad > 0 || route == .accessibility || faults.contains(.readsNoTitles)
        || faults.contains(.readsNoTitlesAfterAChangeOfTab) && state.hasChangedTab
      {
        return .tab(address: address, title: nil)
      }
      return .tab(address: address, title: title(of: address, at: state.ticks))
    }
  }

  private static func thirdWindow(by route: TabRoute) -> TabAnswer {
    .tab(address: ProofPages.start.address, title: route == .appleEvents ? ProofPages.start.titles[0] : nil)
  }

  private func takesForANormalOne(in state: State, since beginning: Beginning) -> Bool {
    faults.contains(.takesAPrivateWindowForANormalOne)
      || faults.contains(.takesAPrivateWindowForANormalOneLater) && state.raises > 1
      || faults.contains(.showsThePrivatePageBeforeASwitch) && state.raises > 1
        && beginning.readsSinceRaise == 3
  }

  private func title(of address: String, at tick: Int) -> String {
    let titles = ProofPages.all.first { $0.address == address }?.titles ?? []
    if titles.isEmpty { return faults.contains(.givesTheAddressAsTitle) ? String(address.dropFirst(7)) : "" }
    return titles[faults.contains(.staysOnOneTitle) ? 0 : tick % titles.count]
  }
}

struct FakeTabReader: TabReading {
  let browser = "com.google.Chrome"
  let route: TabRoute
  let desk: FakeDesk
  let onLate: @Sendable () -> Void

  func activeTab(processID: Int32) async -> TabAnswer {
    guard desk.guardian.mayRead(processID) else { return .unreadable(.failed) }
    let beginning = desk.chrome.beginReading()
    if beginning.isSlow {
      desk.spend(500)
      onLate()
      return .unreadable(.failed)
    }
    if desk.chrome.faults.contains(.isSlow) { desk.spend(250) }
    if !desk.chrome.faults.contains(.readsInNoTime) { await desk.spendUntilAChange(20) }
    return desk.chrome.tab(by: route, since: beginning)
  }
}

struct FakeDriver: ChromeDriving {
  let desk: FakeDesk

  func automation(for processID: Int32) async -> AutomationAnswer {
    if desk.chrome.faults.contains(.isRefused) { return .refused }
    if desk.chrome.faults.contains(.isAnsweredLate) { desk.answerAfterTheFollowerGaveUp() }
    return desk.chrome.faults.contains(.isNotAnswered) ? .notAnswered : .allowed
  }

  func perform(_ command: ChromeCommand, in processID: Int32) async -> Result<String?, AppleEventFailure> {
    guard desk.guardian.mayRead(processID) else { return .failure(.notAllowed) }
    let answer = desk.chrome.perform(command)
    desk.change(isTold: !desk.chrome.faults.contains(.tellsNothing))
    return answer
  }
}

final class FakePages: PageServing {
  private let answer: PageServerState
  private let events = Events()

  init(answer: PageServerState = .ready(port: 47613)) { self.answer = answer }

  var calls: [String] { events.all }

  func start() async -> PageServerState {
    events.add("start")
    return answer
  }

  func stop() { events.add("stop") }
}
