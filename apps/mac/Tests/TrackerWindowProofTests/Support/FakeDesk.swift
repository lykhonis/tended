import Foundation
import Synchronization
import TrackerCollect
import TrackerCore

@testable import TrackerWindowProof

final class FakeDesk: WindowSystem, AppControl {
  static let ownersApp: Int32 = 999
  static let secondApp: Int32 = 500

  enum Fault: Equatable {
    case startsNothing, givesTheOwnersApp, tellsNothing, namesNoDocument, namesNoKind, ownerComesInFront,
      showsPrivateDocument, showsPrivateTitle, showsPrivateTitleBesideItsDocument, staysOpen,
      quitsSlowly, quitsAfterAMinute, blocksTheList, isMissingInTheGuard, hasNoLock, hasTheLockOfASecondChrome,
      hasTheLockOfTheOwnersApp, hasTheLockOfAnotherApp, reportsAnErrorAndLeavesAChrome, endsAndLeavesAChrome,
      endsWhileThePageStands, ownerComesWhileThePageStands, ownerComesForAMomentWhileThePageStands,
      leavesAFolderThatCannotBeRemoved, staysInFrontWhileItQuits, tellsFiveTimesASecond
  }

  struct Window {
    var title: String
    var document: String?
  }

  struct App {
    let app: ProofApp
    var windows: [Window]
  }

  private struct State {
    var now: Int64
    var apps: [Int32: App] = [:]
    var front = FakeDesk.ownersApp
    var untold = 0
    var isWaiting = false
    var isPausedUntilTold = false
    var changes = 0
    var isReading = false
    var isFollowed = false
    var hasFollowerGivenUp = false
    var standing: Int64 = 0
    var read: Set<Int32> = []
    var acted: Set<Int32> = []
    var launches: [AppLaunch] = []
    var quitting: [Int32: Int64] = [:]
    var processorSeconds = 0.0
  }

  let guardian: ReadingGuard
  let invented: String
  let processes: FakeProcesses
  let chrome: FakeChrome
  private let installed: Set<ProofApp>
  private let faults: Set<Fault>
  private let load: Double
  private let state: Mutex<State>

  init(
    invented: String, installed: Set<ProofApp> = Set(ProofApp.allCases), faults: Set<Fault> = [], load: Double = 0.001,
    startingAt now: Int64 = 1_767_600_000_000, chrome: FakeChrome = FakeChrome()
  ) {
    self.chrome = chrome
    self.installed = installed
    self.faults = faults
    self.load = load
    self.invented = invented
    processes = FakeProcesses([Self.ownersApp: 1])
    guardian = ReadingGuard(
      processes: faults.contains(.isMissingInTheGuard) ? FakeProcesses().table : processes.table)
    state = Mutex(State(now: now))
  }

  private var blockedList: String {
    URL(filePath: invented).deletingLastPathComponent().appending(path: "started-apps.json").path
  }

  var now: Int64 { state.withLock { $0.now } }
  var processorSeconds: Double { state.withLock { $0.processorSeconds } }
  var read: Set<Int32> { state.withLock { $0.read } }
  var acted: Set<Int32> { state.withLock { $0.acted } }
  var launches: [AppLaunch] { state.withLock { $0.launches } }
  var running: Set<Int32> { state.withLock { Set($0.apps.keys) } }
  var started: Int { state.withLock { $0.launches.count } }

  func pause(_ duration: Duration) async {
    var left = Int64(duration / .milliseconds(1))
    if left < 50 { await wait { !$0.isReading } }
    while left > 0, !Task.isCancelled {
      let step = min(left, faults.contains(.tellsFiveTimesASecond) ? 200 : 1000)
      await pass(step)
      left -= step
    }
  }

  private func pass(_ milliseconds: Int64) async {
    state.withLock { state in
      state.now += milliseconds
      state.processorSeconds += Double(milliseconds) / 1000 * load
      followRenames(&state)
      if state.apps[state.front]?.app == .chrome, chrome.tick() { tell(&state) }
      disturbTheStandingPage(&state, milliseconds)
    }
    for (processID, time) in state.withLock({ $0.quitting }) where time <= now {
      state.withLock { $0.quitting[processID] = nil }
      close(processID)
    }
    state.withLock { $0.isPausedUntilTold = true }
    while state.withLock({ $0.isFollowed && ($0.untold > 0 || !$0.isWaiting) }), !Task.isCancelled {
      try? await Task.sleep(for: .microseconds(200))
    }
    state.withLock { $0.isPausedUntilTold = false }
  }

  private func disturbTheStandingPage(_ state: inout State, _ milliseconds: Int64) {
    guard chrome.isStanding, let page = state.apps.first(where: { $0.value.app == .chrome })?.key else { return }
    let before = state.standing
    state.standing += milliseconds
    let isHalfway = before < 30_000 && state.standing >= 30_000
    if isHalfway, faults.contains(.endsWhileThePageStands) { state.quitting[page] = state.now }
    if isHalfway, faults.contains(.ownerComesWhileThePageStands) { state.front = Self.ownersApp }
    guard faults.contains(.ownerComesForAMomentWhileThePageStands) else { return }
    if isHalfway {
      state.front = Self.ownersApp
      tell(&state)
    } else if state.front == Self.ownersApp {
      state.front = page
      tell(&state)
    }
  }

  func answerAfterTheFollowerGaveUp() {
    state.withLock { state in
      state.now += 240_000
      state.hasFollowerGivenUp = true
    }
  }

  private func followRenames(_ state: inout State) {
    for (processID, app) in state.apps where app.app == .textEdit {
      guard let document = app.windows[0].document, !FileManager.default.fileExists(atPath: document) else { continue }
      let folder = URL(filePath: document).deletingLastPathComponent().path
      let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
      guard let name = names.first(where: { $0.contains("renamed") }) else { continue }
      change(&state, processID) { $0 = Window(title: name, document: "\(folder)/\(name)") }
    }
  }

  private func change(_ state: inout State, _ processID: Int32, _ change: (inout Window) -> Void) {
    guard var app = state.apps[processID] else { return }
    change(&app.windows[0])
    state.apps[processID] = app
    tell(&state)
  }

  private func tell(_ state: inout State) {
    if state.isFollowed, !state.hasFollowerGivenUp, !faults.contains(.tellsNothing) { state.untold += 1 }
  }

  func change(isTold: Bool) {
    state.withLock { state in
      state.changes += 1
      if isTold { tell(&state) }
    }
  }

  func spend(_ milliseconds: Int64) { state.withLock { $0.now += milliseconds } }

  func spendUntilAChange(_ milliseconds: Int64) async {
    let (end, changes) = state.withLock { state in
      state.isReading = true
      return (state.now + milliseconds, state.changes)
    }
    await wait {
      $0.now < end && $0.changes == changes && !($0.isPausedUntilTold && !$0.isWaiting)
    }
    state.withLock { state in
      state.isReading = false
      state.now = max(state.now, end)
    }
  }

  private func wait(while isOpen: @Sendable (State) -> Bool) async {
    var turns = 0
    while turns < 8, !Task.isCancelled, state.withLock({ isOpen($0) }) {
      try? await Task.sleep(for: .microseconds(100))
      turns += 1
    }
  }

  func changes() -> AsyncStream<Void> {
    state.withLock { state in
      state.isFollowed = true
      state.hasFollowerGivenUp = false
    }
    return AsyncStream(
      unfolding: { await self.nextChange() }, onCancel: { self.state.withLock { $0.isFollowed = false } })
  }

  private func nextChange() async -> Void? {
    while !Task.isCancelled {
      let isTold = state.withLock { state in
        state.isWaiting = state.untold == 0
        if state.untold > 0 { state.untold -= 1 }
        return !state.isWaiting
      }
      if isTold { return () }
      try? await Task.sleep(for: .microseconds(200))
    }
    return nil
  }

  func frontApp() -> FrontApp? {
    state.withLock { state in
      FrontApp(
        processID: state.front, bundleID: state.apps[state.front]?.app.bundleIdentifier ?? "dev.example.owner",
        name: "Sample", declaresWebAddresses: state.apps[state.front]?.app == .chrome, manifestParent: nil,
        startAddress: nil)
    }
  }

  func webAddressApps() -> [String] { ["dev.example.browser", "com.google.Chrome", "com.googlecode.iterm2"] }

  func window(of app: FrontApp) throws(WindowReadFailure) -> WindowFacts {
    let window = state.withLock { state in
      state.read.insert(app.processID)
      return state.apps[app.processID]?.windows.first
    }
    guard let window else { throw .noAnswer }
    if faults.contains(.showsPrivateDocument) {
      return WindowFacts(title: "Private diary", document: "/sample/private/diary.txt", documentKind: .file)
    }
    if faults.contains(.showsPrivateTitle) {
      return WindowFacts(title: "Private diary", document: nil, documentKind: nil)
    }
    if faults.contains(.showsPrivateTitleBesideItsDocument) {
      return WindowFacts(title: "Private diary", document: window.document, documentKind: .file)
    }
    let document = faults.contains(.namesNoDocument) ? nil : window.document
    let kind: DocumentKind? = document.map { FileManager.default.isFolder($0) ? .folder : .file }
    return WindowFacts(
      title: window.title, document: document, documentKind: faults.contains(.namesNoKind) ? nil : kind)
  }

  func isInstalled(_ app: ProofApp) -> Bool { installed.contains(app) }

  func start(_ launch: AppLaunch) async -> Result<Int32, StartFailure> {
    if faults.contains(.startsNothing) { return .failure(.reported("Sample refusal")) }
    if faults.contains(.givesTheOwnersApp) { return .success(Self.ownersApp) }
    if faults.contains(.blocksTheList) {
      try? FileManager.default.createDirectory(atPath: blockedList, withIntermediateDirectories: false)
    }
    if faults.contains(.leavesAFolderThatCannotBeRemoved), let profile = launch.profile {
      try? FileManager.default.createDirectory(atPath: "\(profile)/kept/inner", withIntermediateDirectories: true)
      chmod("\(profile)/kept", 0o500)
    }
    if launch.app == .chrome, let address = launch.arguments.last { chrome.open(address) }
    return state.withLock { state in
      state.launches.append(launch)
      let processID = Int32(state.launches.count)
      state.now += 5
      if let profile = launch.profile, !faults.isDisjoint(with: Self.leavesAChrome) {
        lock(profile, startedAs: processID, &state)
        return faults.contains(.endsAndLeavesAChrome) ? .success(processID) : .failure(.reported("Sample refusal"))
      }
      processes.start(processID, at: state.now)
      if let profile = launch.profile { lock(profile, startedAs: processID, &state) }
      state.apps[processID] = App(app: launch.app, windows: Self.windows(of: launch))
      state.front = faults.contains(.ownerComesInFront) ? Self.ownersApp : processID
      tell(&state)
      return .success(processID)
    }
  }

  private static let leavesAChrome: Set<Fault> = [.reportsAnErrorAndLeavesAChrome, .endsAndLeavesAChrome]

  private func lock(_ profile: String, startedAs processID: Int32, _ state: inout State) {
    if faults.contains(.hasNoLock) { return }
    var holder = processID
    if faults.contains(.hasTheLockOfTheOwnersApp) { holder = Self.ownersApp }
    if !faults.isDisjoint(with: Self.leavesAChrome.union([.hasTheLockOfASecondChrome, .hasTheLockOfAnotherApp])) {
      holder = Self.secondApp
      processes.start(holder, at: state.now)
      let app: ProofApp = faults.contains(.hasTheLockOfAnotherApp) ? .vsCode : .chrome
      state.apps[holder] = App(app: app, windows: [Window(title: "Sample")])
    }
    try? FileManager.default.createSymbolicLink(
      atPath: "\(profile)/SingletonLock", withDestinationPath: "sample-host-\(holder)")
  }

  func bundleIdentifier(of processID: Int32) -> String? {
    state.withLock { $0.apps[processID]?.app.bundleIdentifier }
  }

  private static func windows(of launch: AppLaunch) -> [Window] {
    guard launch.app == .vsCode else { return launch.documents.map { Window(title: name($0), document: $0) } }
    let opened = launch.arguments.filter { $0.contains("Tended proof") }
    let file = opened.last { !FileManager.default.isFolder($0) }
    let place = opened.first.map(name)?.replacing(".code-workspace", with: " (Workspace)")
    return [Window(title: [file.map(name), place].compactMap(\.self).joined(separator: " — "), document: file)]
  }

  private static func name(_ path: String) -> String { URL(filePath: path).lastPathComponent }

  func bringToFront(_ processID: Int32) -> Bool {
    state.withLock { state in
      state.acted.insert(processID)
      state.front = processID
      tell(&state)
      return true
    }
  }

  func raiseOtherWindow(_ processID: Int32) -> Bool {
    state.withLock { state in
      state.acted.insert(processID)
      if state.apps[processID]?.app == .chrome { chrome.raiseOther() }
      state.changes += 1
      state.apps[processID]?.windows.reverse()
      tell(&state)
      return true
    }
  }

  func askToQuit(_ processID: Int32) {
    state.withLock { state in
      state.acted.insert(processID)
      if state.apps[processID]?.app == .chrome { chrome.askToQuit() }
      if faults.contains(.staysInFrontWhileItQuits) { tell(&state) } else { state.front = Self.ownersApp }
    }
    if faults.contains(.staysOpen) { return }
    let isSlow = faults.contains(.quitsSlowly)
    if isSlow || faults.contains(.quitsAfterAMinute) {
      state.withLock { $0.quitting[processID] = $0.quitting[processID] ?? $0.now + (isSlow ? 2000 : 60_000) }
      return
    }
    close(processID)
  }

  func close(_ processID: Int32) {
    state.withLock { state in
      state.apps[processID] = nil
      if faults.contains(.staysInFrontWhileItQuits), state.front == processID { state.front = Self.ownersApp }
    }
    processes.end(processID)
    processes.tellFirstEnd(of: processID)
  }

  func runs(_ processID: Int32, since time: Int64?) {
    if let time { processes.start(processID, at: time) }
  }
}

extension FileManager {
  fileprivate func isFolder(_ path: String) -> Bool {
    var isFolder: ObjCBool = false
    return fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
  }
}
