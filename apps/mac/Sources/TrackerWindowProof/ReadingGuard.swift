import Synchronization
import TrackerCollect
import TrackerCore

enum PartEnd {
  case showedOther, mixedTab
}

struct GuardedReading {
  let timed: TimedReading
  let failure: WindowReadFailure?
  let partEnd: PartEnd?
  let showsAccessibilityModes: Bool

  var showedOther: Bool { partEnd == .showedOther }

  var tab: TabAnswer? {
    if case .reading(let reading) = timed.content { reading.tab } else { nil }
  }

  var tabFailure: TabFailure? {
    if case .unreadable(let failure) = tab { failure } else { nil }
  }

  fileprivate init(
    timed: TimedReading, failure: WindowReadFailure?, partEnd: PartEnd?, showsAccessibilityModes: Bool = false
  ) {
    self.timed = timed
    self.failure = failure
    self.partEnd = partEnd
    self.showsAccessibilityModes = showsAccessibilityModes
  }
}

final class ReadingGuard: Sendable {
  private struct Entry {
    let startTime: Int64
    let windows: InventedWindows
    var hasShownOther = false
  }

  private static let ownWebAddressApps: Set<String> = [ProofApp.chrome.bundleIdentifier, "com.googlecode.iterm2"]
  // iTerm counts as no browser, so without a stand-in a list of iTerm and the owner's browsers would count as empty,
  // which means that the system could not say.
  private static let otherBrowser = "proof.other-browser"

  private let processes: ProcessTable
  private let entries = Mutex<[Int32: Entry]>([:])

  init(processes: ProcessTable) {
    self.processes = processes
  }

  func enter(_ processID: Int32, startedAt startTime: Int64, showing windows: InventedWindows) {
    entries.withLock { $0[processID] = Entry(startTime: startTime, windows: windows) }
    processes.whenEnded(processID) { [weak self] in self?.leave(processID, startedAt: startTime) }
  }

  func mayRead(_ processID: Int32) -> Bool { living(processID).map { !$0.hasShownOther } ?? false }

  func letGo(_ processID: Int32) {
    entries.withLock { $0[processID] = nil }
  }

  private func living(_ processID: Int32) -> Entry? {
    guard let entry = entries.withLock({ $0[processID] }) else { return nil }
    if processes.startTime(processID) == entry.startTime { return entry }
    leave(processID, startedAt: entry.startTime)
    return nil
  }

  private func leave(_ processID: Int32, startedAt startTime: Int64) {
    entries.withLock { if $0[processID]?.startTime == startTime { $0[processID] = nil } }
  }

  func reading(at: Int64, of app: FrontApp?, read: (FrontApp) async -> TakenReading) async -> GuardedReading {
    func skipped(failure: WindowReadFailure? = nil, partEnd: PartEnd? = nil) -> GuardedReading {
      GuardedReading(timed: TimedReading(at: at, content: .skipped), failure: failure, partEnd: partEnd)
    }
    guard let app, let entry = living(app.processID), !entry.hasShownOther else { return skipped() }
    let taken = await read(app)
    guard living(app.processID)?.startTime == entry.startTime else { return skipped() }
    switch entry.windows.judge(taken.reading) {
    case .nothing: return skipped(failure: taken.failure)
    case .accessibilityModes:
      return GuardedReading(
        timed: TimedReading(at: at, content: .skipped), failure: nil, partEnd: nil, showsAccessibilityModes: true)
    case .mixed: return skipped(partEnd: .mixedTab)
    case .other:
      entries.withLock { $0[app.processID]?.hasShownOther = true }
      return skipped(partEnd: .showedOther)
    case .own:
      return GuardedReading(
        timed: TimedReading(at: at, content: .reading(cut(taken.reading))), failure: taken.failure, partEnd: nil)
    }
  }

  private func cut(_ reading: WindowReading) -> WindowReading {
    let listed = reading.webAddressApps
    let own = listed.filter(Self.ownWebAddressApps.contains)
    return reading.replacing(webAddressApps: own.count == listed.count ? own : own + [Self.otherBrowser])
  }
}

extension WindowReading {
  fileprivate func replacing(webAddressApps: [String]) -> WindowReading {
    WindowReading(
      app: app, appName: appName, webAddressApps: webAddressApps, declaresWebAddresses: declaresWebAddresses,
      manifestParent: manifestParent, startAddress: startAddress, title: title, document: document,
      documentKind: documentKind, tab: tab)
  }
}
