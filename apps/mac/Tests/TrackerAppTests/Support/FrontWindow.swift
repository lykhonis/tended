import AppKit
import SwiftUI
import Testing

enum Key: UInt16 {
  case enter = 36
  case space = 49
  case down = 125

  var characters: String {
    switch self {
    case .enter: "\r"
    case .space: " "
    case .down: "\u{F701}"
    }
  }
}

final class FrontWindow: NSWindow {
  override var isKeyWindow: Bool { true }

  init() {
    super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    isReleasedWhenClosed = false
  }

  func show(_ view: some View) async {
    contentViewController = NSHostingController(rootView: view)
    layoutIfNeeded()
    NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: self)
    try? await Task.sleep(for: .milliseconds(200))
  }
}

extension NSWindow {
  func press(_ key: Key) async throws {
    try send(key)
    try await Task.sleep(for: .milliseconds(50))
  }

  func send(_ key: Key) throws {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      let event = try #require(
        NSEvent.keyEvent(
          with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: windowNumber, context: nil,
          characters: key.characters, charactersIgnoringModifiers: key.characters, isARepeat: false,
          keyCode: key.rawValue))
      sendEvent(event)
    }
  }
}
