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
    var reader = WindowReader(system: FakeWindows(listed: listed, window: .success(Self.facts)), tabs: [])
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
    var reader = WindowReader(system: system, tabs: [])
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
    var reader = WindowReader(system: system, tabs: [])
    let taken = await reader.reading(of: app, settings: Self.settings)
    #expect(taken.reading == Self.reading(of: app, listed: []))
    #expect(system.windowsAsked == 0)
    #expect(system.listsAsked == 0)
  }

  @Test func withoutTheListOfTheSystemNoWindowIsAsked() async {
    let system = FakeWindows(listed: [], window: .success(Self.facts))
    var reader = WindowReader(system: system, tabs: [])
    _ = await reader.reading(of: Self.app("dev.example.editor"), settings: Self.settings)
    #expect(system.windowsAsked == 0)
  }

  @Test(arguments: [WindowReadFailure.noPermission, .noAnswer])
  func aWindowThatCannotBeReadLeavesTheApp(failure: WindowReadFailure) async {
    let app = Self.app("dev.example.editor")
    let listed = ["dev.example.browser"]
    var reader = WindowReader(system: FakeWindows(listed: listed, window: .failure(failure)), tabs: [])
    let taken = await reader.reading(of: app, settings: Self.settings)
    #expect(taken == TakenReading(reading: Self.reading(of: app, listed: listed), failure: failure))
  }

  @Test func theListIsReadAgainForAnAppThatIsNewAndWhileItIsEmpty() async {
    let system = FakeWindows(listed: ["dev.example.browser"], window: .success(Self.facts))
    var reader = WindowReader(system: system, tabs: [])
    for name in ["one", "one", "two", "one", "two"] {
      _ = await reader.reading(of: Self.app("dev.example.\(name)"), settings: Self.settings)
    }
    #expect(system.listsAsked == 2)

    let silent = FakeWindows(listed: [], window: .success(Self.facts))
    var other = WindowReader(system: silent, tabs: [])
    for _ in 0..<3 { _ = await other.reading(of: Self.app("dev.example.one"), settings: Self.settings) }
    #expect(silent.listsAsked == 3)
  }

  private static let withTabs = settings.replacing(chromeTabs: true)

  @Test(arguments: [["dev.example.browser"], ["dev.example.other"], []], [true, false])
  func theTabOfABrowserIsAskedOfItsReaderAndNeverOfTheWindow(listed: [String], declares: Bool) async {
    let system = FakeWindows(listed: listed, window: .success(Self.facts))
    let tabs = FakeTabs(browser: "dev.example.browser")
    let others = FakeTabs(browser: "dev.example.other")
    var reader = WindowReader(system: system, tabs: [others, tabs])
    let taken = await reader.reading(of: Self.app("dev.example.browser", declares: declares), settings: Self.withTabs)
    #expect(taken.reading.tab == FakeTabs.answer)
    #expect(taken.reading.title == nil && taken.reading.document == nil)
    #expect(tabs.asked == [41])
    #expect(others.asked.isEmpty)
    #expect(system.windowsAsked == 0)
  }

  @Test(arguments: [
    settings, settings.replacing(windows: false, chromeTabs: true),
    withTabs.replacing(excludedApps: ["dev.example.browser"]),
  ])
  func withTheSwitchOffOrTheBrowserExcludedNeitherIsAsked(settings: CaptureSettings) async {
    let system = FakeWindows(listed: ["dev.example.other"], window: .success(Self.facts))
    let tabs = FakeTabs(browser: "dev.example.browser")
    var reader = WindowReader(system: system, tabs: [tabs])
    let taken = await reader.reading(of: Self.app("dev.example.browser"), settings: settings)
    #expect(taken.reading.tab == nil)
    #expect(tabs.asked.isEmpty)
    #expect(system.windowsAsked == 0)
  }

  @Test(arguments: [
    app("dev.example.second"), app("dev.example.browser.app.one"),
    app("dev.example.web", parent: "dev.example.browser"),
    app(nil, declares: true),
  ])
  func aReaderIsAskedOnlyForItsOwnBrowser(app: FrontApp) async {
    let tabs = FakeTabs(browser: "dev.example.browser")
    let system = FakeWindows(listed: ["dev.example.browser", "dev.example.second"], window: .success(Self.facts))
    var reader = WindowReader(system: system, tabs: [tabs])
    #expect(await reader.reading(of: app, settings: Self.withTabs).reading.tab == nil)
    #expect(tabs.asked.isEmpty)
    #expect(system.windowsAsked == 0)
  }
}

private final class FakeTabs: TabReading {
  static let answer = TabAnswer.tab(address: "https://one.example/", title: "Sample")

  let browser: String
  private let processes = Mutex<[Int32]>([])

  init(browser: String) { self.browser = browser }

  var asked: [Int32] { processes.withLock { $0 } }

  func activeTab(processID: Int32) async -> TabAnswer {
    processes.withLock { $0.append(processID) }
    return Self.answer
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
