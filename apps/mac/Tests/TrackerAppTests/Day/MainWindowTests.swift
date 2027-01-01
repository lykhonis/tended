import SwiftUI
import Testing
import TrackerCore
import TrackerReport

@testable import TrackerApp

@MainActor private final class ToldWindow {
  let window = KeyboardWindow()

  var words: Set<String> { Set(window.accessibleElements.flatMap { [$0.label, $0.value] }.compactMap(\.self)) }

  func open(_ view: some View) {
    VoiceOver.tell(true)
    window.contentView = NSHostingView(rootView: view)
    window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
    window.orderFrontRegardless()
  }

  func close() {
    window.close()
    VoiceOver.tell(false)
  }

  // Reading the elements without a pause leaves SwiftUI no time to draw.
  func until(_ condition: () -> Bool) async {
    for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(200)) }
  }

  func press(_ label: String) throws { try #require(window.element(labeled: label)).press() }
}

@MainActor @Suite(.serialized, .oneKeyboard) struct MainWindowTests {
  private nonisolated static let now = InventedDay.at("12:00")

  private let loader = FakeLoader(.ofWork())
  private let app: AppModel
  private let window = ToldWindow()

  init() {
    let services = AppServices.sample(HealthBench(), calculation: loader)
    app = AppModel(
      name: "Tended Dev", paths: AppPaths(bundleName: "Tended Dev", homeDirectory: "/Users/sample"),
      build: BuildMode(isDebug: true, isInSandbox: false),
      login: LoginItemModel(service: NoLoginItem(), isAvailable: false), preferences: MemoryPreferences(),
      menuBar: MenuBarFakes(reducesMotion: true).parts, wakes: AsyncStream { _ in },
      now: { Self.now }, open: { services })
  }

  private func open() {
    window.open(
      MainWindow(model: app).frame(width: WindowLook.width, height: WindowLook.height)
        .environment(\.locale, Locale(identifier: "en_GB")))
  }

  private var showsTheDay: Bool { window.words.isSuperset(of: ["Today", InventedDay.clientA.name]) }

  @Test func aRunningAppShowsTheDay() async {
    await app.start()
    open()
    defer { window.close() }
    await window.until { showsTheDay }
    #expect(showsTheDay, "\(window.words)")
    await app.stop()
  }

  @Test func theDayShowsInAWindowThatWasOpenBeforeTheAppRan() async {
    open()
    defer { window.close() }
    await window.until { window.words.contains("Loading") }
    #expect(window.words.contains("Loading") && !showsTheDay, "\(window.words)")
    await app.start()
    await window.until { showsTheDay }
    #expect(showsTheDay, "\(window.words)")
    await app.stop()
  }

  @Test func aWindowThatIsOpenedAgainShowsTheDayThatWasChosen() async throws {
    await app.start()
    open()
    defer { window.close() }
    await window.until { showsTheDay }
    let today = ZoneHistory.day(at: Self.now, in: .autoupdatingCurrent)
    let dayBefore = try #require(DayText.words(CalendarDay.day(today, plus: -1), locale: .autoupdatingCurrent))
    #expect(!window.words.contains(dayBefore))
    try window.press("Previous day")
    await window.until { window.words.contains(dayBefore) }
    #expect(window.words.contains(dayBefore), "\(window.words)")
    window.window.goAway()
    let loads = loader.calls.value.count
    window.window.comeForward()
    await window.until { loader.calls.value.count > loads && showsTheDay }
    #expect(showsTheDay && window.words.contains(dayBefore), "\(window.words)")
    await app.stop()
  }

  @Test func thePopoverNamesTheWindowByItsTitle() async {
    window.open(
      PopoverView(model: app, quit: {}).frame(width: Look.Popover.width))
    defer { window.close() }
    let words: Set = ["Timeline", "Settings…", "Quit"]
    await window.until { window.words.isSuperset(of: words) }
    #expect(window.words.isSuperset(of: words), "\(window.words)")
  }
}
