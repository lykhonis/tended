import AppKit
import SwiftUI

/// Lies over the edge of the sidebar and takes the press, so the split view never begins a drag.
struct SidebarEdgeCover: NSViewRepresentable {
  func makeNSView(context: Context) -> Cover { Cover() }
  func updateNSView(_ view: Cover, context: Context) {}

  final class Cover: NSView {
    override func mouseDown(with event: NSEvent) {}
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func isAccessibilityElement() -> Bool { false }
  }
}
