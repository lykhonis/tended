import AppKit
import SwiftUI
import Testing

@testable import TrackerApp

final class KeyboardWindow: NSPanel {
  private static weak var front: NSWindow?

  // A test must not take the keyboard from whoever uses the computer, so only the answer of the application changes.
  private static let answersForTheApplication: Bool = {
    guard let method = class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.keyWindow))
    else { return false }
    let answer: @convention(block) (NSApplication) -> NSWindow? = { _ in MainActor.assumeIsolated { front } }
    method_setImplementation(method, imp_implementationWithBlock(answer))
    return true
  }()

  private let scale: CGFloat?
  private let hasFocus = SharedValue(false)
  private var isSeen = true {
    didSet { NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self) }
  }

  override var isKeyWindow: Bool { true }
  override var backingScaleFactor: CGFloat { scale ?? super.backingScaleFactor }
  override var occlusionState: NSWindow.OcclusionState { isSeen ? .visible : [] }

  // AppKit and SwiftUI ask the window this for the setting "Keyboard navigation" of macOS.
  @objc(_allowsAnyValidResponder) private func hasKeyboardNavigation() -> Bool { true }

  init(scale: CGFloat? = nil) {
    self.scale = scale
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    isReleasedWhenClosed = false
  }

  func open(_ view: some View) async throws {
    try #require(OneKeyboard.isHeld && Self.answersForTheApplication)
    // macOS draws no frame of a window off the screen, so an animation there would never end.
    let content = NSHostingView(
      rootView: view.transaction { $0.disablesAnimations = true }.modifier(FocusWithin(hasFocus: hasFocus)))
    contentView = content
    setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
    layoutIfNeeded()
    // Before the first layout is over no control is known, and a window that comes forward gives none the focus.
    await until { !content.acceptsFirstResponder }
    comeForward()
    await until { hasFocus.value }
    try #require(hasFocus.value)
  }

  func goAway() {
    isSeen = false
    orderOut(nil)
  }

  func hide() async {
    goAway()
    await until { !hasFocus.value }
  }

  func comeForward(isSeenFirst: Bool = true) {
    if isSeenFirst { isSeen = true }
    Self.front = self
    orderFrontRegardless()
    becomeKey()
    if !isSeenFirst { isSeen = true }
  }

  func tab() async {
    selectNextKeyView(nil)
    await Self.whatFollows()
  }

  var focusedFrame: CGRect? {
    (firstResponder as? NSView).map { $0.convert($0.bounds, to: nil) }
  }

  func place(where fits: (CGRect) -> Bool) async throws -> CGPoint {
    for _ in 0..<12 {
      if let frame = focusedFrame, fits(frame) { return CGPoint(x: frame.midX, y: frame.midY) }
      await tab()
    }
    throw NoSuchPlace()
  }

  func click(_ place: CGPoint) async throws {
    try await pressMouse(at: place)
    try await releaseMouse(at: place)
  }

  func pressMouse(at place: CGPoint) async throws {
    try send(.leftMouseDown, at: place)
    await Self.whatFollows()
  }

  func releaseMouse(at place: CGPoint) async throws {
    try send(.leftMouseUp, at: place)
    await Self.whatFollows()
  }

  private func send(_ type: NSEvent.EventType, at place: CGPoint) throws {
    let event = try #require(
      NSEvent.mouseEvent(
        with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    sendEvent(event)
  }

  func orderOfTab() async -> [ObjectIdentifier] {
    var order: [ObjectIdentifier] = []
    while let next = firstResponder.map(ObjectIdentifier.init), !order.contains(next) {
      order.append(next)
      await tab()
    }
    return order
  }

  func type(_ key: Key) async throws {
    try send(key)
    await Self.whatFollows()
  }

  override func close() {
    if Self.front === self { Self.front = nil }
    super.close()
  }

  // Tasks of the main actor begin in their order, so all that a key has caused has begun before this returns.
  private static func whatFollows() async { await Task {}.value }
}

private struct NoSuchPlace: Error {}

private struct FocusWithin: ViewModifier {
  let hasFocus: SharedValue<Bool>
  @FocusedValue(\.isWithin) private var isWithin

  func body(content: Content) -> some View {
    content.focusedValue(\.isWithin, true)
      .onChange(of: isWithin, initial: true) { hasFocus.value = isWithin ?? false }
  }
}

extension FocusedValues {
  @Entry fileprivate var isWithin: Bool?
}
