import Synchronization
import Testing
import TrackerCore

@testable import TrackerCollect

@Suite struct WindowReaderTests {
  private static let facts = WindowFacts(title: "Notes", document: "/sample/notes.txt", documentKind: .file)

  private static let settings = CaptureSettings.defaults.replacing(
    windows: true, excludedApps: ["dev.example.excluded"])

  private static func app(_ bundleID: String?, declares: Bool = false, parent: String? = nil) -> FrontApp {
    FrontApp(
      processID: 41, bundleID: bundleID, name: "Sample", declaresWebAddresses: declares, manifestParent: parent,
      startAddress: parent.map { _ in "https://allowed.example/" })
  }

  private static func reading(
    of app: FrontApp, listed: [String], facts: WindowFacts? = nil
  ) -> WindowReading {
    WindowReading(
      app: app.bundleID, appName: app.name, webAddressApps: listed, declaresWebAddresses: app.declaresWebAddresses,
      manifestParent: app.manifestParent, startAddress: app.startAddress, title: facts?.title,
      document: facts?.document, documentKind: facts?.documentKind, tab: nil)
  }

  @Test(arguments: ["dev.example.editor", "com.googlecode.iterm2"])
  func theWindowOfAnAppThatIsNoBrowserIsRead(bundleID: String) async {
    let listed = ["dev.example.browser", "com.googlecode.iterm2"]
    var reader = WindowReader(system: FakeWindows(listed: listed, window: .success(Self.facts)))
    let app = Self.app(bundleID)
    let taken = await reader.reading(of: app, settings: Self.settings)
    #expect(taken == TakenReading(reading: Self.reading(of: app, listed: listed, facts: Self.facts), failure: nil))
  }

  @Test(arguments: [
    app("dev.example.browser"), app("dev.example.new", declares: true),
    app("dev.example.web", parent: "dev.example.browser"), app("dev.example.browser.app.one"), app(nil),
  ])
  func theWindowOfABrowserAWebAppOrNoAppIsNeverAsked(app: FrontApp) async {
    let system = FakeWindows(listed: ["dev.example.browser"], window: .success(Self.facts))
    var reader = WindowReader(system: system)
    let taken = await reader.reading(of: app, settings: Self.settings)
    #expect(taken.reading == Self.reading(of: app, listed: ["dev.example.browser"]))
    #expect(system.windowsAsked == 0)
  }

  @Test(arguments: [
    app("dev.example.excluded"), app("com.apple.Passwords"), app("com.apple.keychainaccess"),
    app("dev.example.web", parent: "dev.example.excluded"),
  ])
  func ofAnExcludedAppNothingMoreIsAsked(app: FrontApp) async {
    let system = FakeWindows(listed: ["dev.example.browser"], window: .success(Self.facts))
    var reader = WindowReader(system: system)
    let taken = await reader.reading(of: app, settings: Self.settings)
    #expect(taken.reading == Self.reading(of: app, listed: []))
    #expect(system.windowsAsked == 0)
    #expect(system.listsAsked == 0)
  }

  @Test func withoutTheListOfTheSystemNoWindowIsAsked() async {
    let system = FakeWindows(listed: [], window: .success(Self.facts))
    var reader = WindowReader(system: system)
    _ = await reader.reading(of: Self.app("dev.example.editor"), settings: Self.settings)
    #expect(system.windowsAsked == 0)
  }

  @Test(arguments: [WindowReadFailure.noPermission, .noAnswer])
  func aWindowThatCannotBeReadLeavesTheApp(failure: WindowReadFailure) async {
    let app = Self.app("dev.example.editor")
    let listed = ["dev.example.browser"]
    var reader = WindowReader(system: FakeWindows(listed: listed, window: .failure(failure)))
    let taken = await reader.reading(of: app, settings: Self.settings)
    #expect(taken == TakenReading(reading: Self.reading(of: app, listed: listed), failure: failure))
  }

  @Test func theListIsReadAgainForAnAppThatIsNewAndWhileItIsEmpty() async {
    let system = FakeWindows(listed: ["dev.example.browser"], window: .success(Self.facts))
    var reader = WindowReader(system: system)
    for name in ["one", "one", "two", "one", "two"] {
      _ = await reader.reading(of: Self.app("dev.example.\(name)"), settings: Self.settings)
    }
    #expect(system.listsAsked == 2)

    let silent = FakeWindows(listed: [], window: .success(Self.facts))
    var other = WindowReader(system: silent)
    for _ in 0..<3 { _ = await other.reading(of: Self.app("dev.example.one"), settings: Self.settings) }
    #expect(silent.listsAsked == 3)
  }
}

private final class FakeWindows: WindowSystem {
  private let listed: [String]
  private let answer: Result<WindowFacts, WindowReadFailure>
  private let asked = Mutex((lists: 0, windows: 0))

  init(listed: [String], window: Result<WindowFacts, WindowReadFailure>) {
    self.listed = listed
    answer = window
  }

  var listsAsked: Int { asked.withLock { $0.lists } }
  var windowsAsked: Int { asked.withLock { $0.windows } }

  func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
  func frontApp() -> FrontApp? { nil }

  func webAddressApps() -> [String] {
    asked.withLock { $0.lists += 1 }
    return listed
  }

  func window(of app: FrontApp) throws(WindowReadFailure) -> WindowFacts {
    asked.withLock { $0.windows += 1 }
    return try answer.get()
  }
}
