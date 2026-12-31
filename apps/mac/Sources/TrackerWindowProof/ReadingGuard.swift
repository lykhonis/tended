import TrackerCore

struct GuardedReading {
  let timed: TimedReading

  fileprivate init(timed: TimedReading) {
    self.timed = timed
  }
}

struct ReadingGuard {
  private static let ownWebAddressApps: Set<String> = ["com.google.Chrome", "com.googlecode.iterm2"]
  // An empty list means that the system could not say, so a list of the owner's other browsers may not become empty.
  private static let otherBrowser = "proof.other-browser"

  let started: Set<Int32>

  func reading(at: Int64, processID: Int32, read: () -> WindowReading) -> GuardedReading {
    GuardedReading(timed: TimedReading(at: at, content: started.contains(processID) ? .reading(cut(read())) : .skipped))
  }

  private func cut(_ reading: WindowReading) -> WindowReading {
    let listed = reading.webAddressApps
    let own = listed.filter(Self.ownWebAddressApps.contains)
    return reading.replacing(webAddressApps: own.isEmpty && !listed.isEmpty ? [Self.otherBrowser] : own)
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
