import AppKit
import SwiftUI

extension View {
  /// After the window has become key and macOS has given the focus to its first control.
  func onWindowKey(_ act: @escaping () -> Void) -> some View { background { WindowKey(act: act) } }
}

private struct WindowKey: NSViewRepresentable {
  let act: () -> Void

  func makeNSView(context: Context) -> KeyView { KeyView() }
  func updateNSView(_ view: KeyView, context: Context) { view.act = act }
}

private final class KeyView: NSView {
  var act: () -> Void = {}

  override func viewWillMove(toWindow newWindow: NSWindow?) {
    super.viewWillMove(toWindow: newWindow)
    let name = NSWindow.didBecomeKeyNotification
    let center = NotificationCenter.default
    if let window { center.removeObserver(self, name: name, object: window) }
    if let newWindow { center.addObserver(self, selector: #selector(becameKey), name: name, object: newWindow) }
  }

  @objc private func becameKey() { Task { act() } }
}
