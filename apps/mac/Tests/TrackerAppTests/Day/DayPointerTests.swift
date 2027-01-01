import SwiftUI
import Testing
import TrackerCore

@testable import TrackerApp

extension NSWindow {
  // Reading the elements without a pause leaves SwiftUI no time to draw.
  fileprivate func frame(ofElementLabeled label: String) async throws -> CGRect {
    for _ in 0..<100 where element(labeled: label)?.frame == nil { try? await Task.sleep(for: .milliseconds(100)) }
    return try #require(element(labeled: label)?.frame)
  }

  fileprivate func center(ofElementLabeled label: String) async throws -> CGPoint {
    let place = convertFromScreen(try await frame(ofElementLabeled: label))
    return CGPoint(x: place.midX, y: place.midY)
  }

  fileprivate var popover: NSWindow? { childWindows?.first { $0.isVisible } }

  fileprivate var anchor: CGRect? {
    let popover = popover?.perform(NSSelectorFromString("_popover"))?.takeUnretainedValue() as? NSPopover
    return popover?.positioningRect
  }
}

@MainActor @Suite(.serialized, .oneKeyboard) struct DayPointerTests {
  private let isMouseDown = SharedValue(false)

  private func open(_ bench: DayBench, height: CGFloat = WindowLook.height, scale: CGFloat? = nil) async throws
    -> KeyboardWindow
  {
    VoiceOver.tell(true)
    let window = KeyboardWindow(scale: scale)
    await bench.show()
    try await window.open(
      DayView(model: bench.model, isMouseDown: { [isMouseDown] in isMouseDown.value })
        .frame(width: WindowLook.width, height: height))
    return window
  }

  private func close(_ window: KeyboardWindow) {
    window.close()
    VoiceOver.tell(false)
  }

  private func settle() async {
    for _ in 0..<50 { await Task.yield() }
  }

  @Test func aPressOfTheMouseOnATitleSelectsNothingAndArrowDownThenPicksTheFirstRow() async throws {
    let bench = DayBench()
    let window = try await open(bench)
    defer { close(window) }
    let place = try await window.center(ofElementLabeled: "Site copy")
    let before = window.firstResponder
    isMouseDown.value = true
    try await window.pressMouse(at: place)
    await until { window.firstResponder !== before }
    await settle()
    #expect(window.firstResponder !== before && bench.model.selection == nil)
    try await window.type(.down)
    #expect(bench.model.selection == DaySelection(row: try #require(bench.model.content).rows[0], range: nil))
    try await window.releaseMouse(at: place)
    isMouseDown.value = false
  }

  @Test func theSmallWindowPointsAtTheNameOfTheClientItWasDroppedOn() async throws {
    let bench = DayBench()
    let window = try await open(bench)
    defer { close(window) }
    #expect(bench.model.drop(["ses-tools"], on: try #require(bench.model.target("client-a"))))
    await until { window.anchor != nil }
    let anchor = try #require(window.anchor)
    let name = try await window.frame(ofElementLabeled: InventedDay.clientA.name)
    #expect(abs(anchor.width - name.width) < 1 && abs(anchor.height - name.height) < 1, "\(anchor) \(name)")
  }

  @Test func theSmallWindowPointsAtTheChipOfTheProjectItWasDroppedOn() async throws {
    var day = InventedDay.ofWork()
    let website = ConfigProject(id: "website", name: "Website", archived: false)
    day.clients = day.clients.map { $0.id == "client-a" ? $0.replacing(projects: [website]) : $0 }
    let bench = DayBench(day)
    let window = try await open(bench)
    defer { close(window) }
    #expect(bench.model.drop(["ses-tools"], on: try #require(bench.model.target("client-a", project: "website"))))
    await until { window.anchor != nil }
    let anchor = try #require(window.anchor)
    let chip = try await window.frame(ofElementLabeled: "Website")
    #expect(anchor.width < 2 * chip.width && anchor.height < 2 * chip.height, "\(anchor) \(chip)")
  }

  private static func day(ofClientAWith sessions: Int) -> InventedDay {
    var day = InventedDay.ofWork()
    let website = ConfigProject(id: "website", name: "Website", archived: false)
    day.clients = day.clients.map { $0.id == "client-a" ? $0.replacing(projects: [website]) : $0 }
    for number in 0..<sessions {
      let (id, start) = ("ses-long-\(number)", 10 + 3 * number)
      day.seen(id, in: "/work/a", title: "Long \(number)")
      day.agent(id, from: "\(start / 60):\(start % 60)", until: "\(start / 60):\((start % 60) + 2)")
    }
    return day
  }

  private func visibleFrame(of window: NSWindow) throws -> CGRect {
    let area = try #require(window.accessibleElements.first { $0.role == NSAccessibility.Role.scrollArea.rawValue })
    return try #require(area.frame)
  }

  @Test(arguments: [(CGFloat(640), 24), (420, 10)], [false, true])
  func theSmallWindowOpensAtTheNameOfATallGroupThatWasScrolledOut(size: (height: CGFloat, sessions: Int), isChip: Bool)
    async throws
  {
    let bench = DayBench(Self.day(ofClientAWith: size.sessions))
    let window = try await open(bench, height: size.height)
    defer { close(window) }
    let last = try #require(bench.model.content?.rows.last)
    bench.model.select(nil, on: last)
    let area = try visibleFrame(of: window)
    let label = isChip ? "Website" : InventedDay.clientA.name
    for _ in 0..<100 {
      if let frame = window.element(labeled: label)?.frame, frame.maxY > area.maxY { break }
      try? await Task.sleep(for: .milliseconds(100))
    }
    let scrolledOut = try #require(window.element(labeled: label)?.frame)
    try #require(scrolledOut.minY >= area.maxY, "\(scrolledOut) \(area)")
    let target = try #require(bench.model.target("client-a", project: isChip ? "website" : nil))
    #expect(bench.model.drop(["ses-tools"], on: target))
    await until { window.anchor != nil }
    #expect(window.anchor != nil)
    var name = try await window.frame(ofElementLabeled: label)
    for _ in 0..<50 where name.maxY > area.maxY - DayLook.axis || name.minY < area.minY {
      try? await Task.sleep(for: .milliseconds(100))
      name = try await window.frame(ofElementLabeled: label)
    }
    #expect(name.maxY <= area.maxY - DayLook.axis + 1 && name.minY >= area.minY, "\(name) \(area)")
  }

  @Test func aNameThatIsVisibleAlreadyDoesNotMove() async throws {
    let bench = DayBench()
    let window = try await open(bench)
    defer { close(window) }
    let before = try await window.frame(ofElementLabeled: InventedDay.clientA.name)
    #expect(bench.model.drop(["ses-tools"], on: try #require(bench.model.target("client-a"))))
    await until { window.anchor != nil }
    #expect(try await window.frame(ofElementLabeled: InventedDay.clientA.name) == before)
  }

  @Test(
    arguments: [CGFloat(1), 2], [(CGFloat(24), false), (27, false), (30, false), (24, true), (27, true), (30, true)])
  func aNameRightBelowTheHoursDoesNotMove(scale: CGFloat, place: (distance: CGFloat, isChip: Bool)) async throws {
    let (distance, isChip) = place
    let bench = DayBench(Self.day(ofClientAWith: 10))
    let window = try await open(bench, height: WindowLook.smallestHeight, scale: scale)
    defer { close(window) }
    let label = isChip ? "Website" : InventedDay.clientA.name
    let top = try visibleFrame(of: window).maxY
    let start = top - (try await window.frame(ofElementLabeled: label)).maxY
    let scroll = try #require(window.descendants(NSScrollView.self).first { $0.documentView != nil })
    // AppKit scrolls to whole pixels, and from any other place SwiftUI also moves what is visible already.
    scroll.documentView?.scroll(CGPoint(x: 0, y: start - distance))
    func fromTheTop() -> CGFloat? { window.element(labeled: label)?.frame.map { top - $0.maxY } }
    for _ in 0..<50 where fromTheTop() == start { try? await Task.sleep(for: .milliseconds(100)) }
    let before = try #require(fromTheTop())
    try #require(before >= DayLook.axis && abs(before - distance) < 1, "\(before)")
    let target = try #require(bench.model.target("client-a", project: isChip ? "website" : nil))
    #expect(bench.model.drop(["ses-tools"], on: target))
    await until { window.anchor != nil }
    #expect(window.anchor != nil && fromTheTop() == before, "\(before) \(String(describing: fromTheTop()))")
  }
}
