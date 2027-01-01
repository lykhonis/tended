import AppKit
import SwiftUI

/// SwiftUI resets the limits of the split view item at every change, so a constraint holds the width.
struct SidebarWidth: NSViewRepresentable {
  let width: CGFloat

  func makeNSView(context: Context) -> Anchor { Anchor(width: width) }
  func updateNSView(_ view: Anchor, context: Context) {}

  final class Anchor: NSView {
    private let width: CGFloat
    private var constraint: NSLayoutConstraint?

    init(width: CGFloat) {
      self.width = width
      super.init(frame: .zero)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      constraint?.isActive = false
      constraint = nil
      guard window != nil, let (split, pane) = enclosingPane() else { return }
      split.autosaveName = nil
      let fixed = pane.widthAnchor.constraint(equalToConstant: width)
      fixed.isActive = true
      constraint = fixed
    }

    private func enclosingPane() -> (split: NSSplitView, pane: NSView)? {
      var view: NSView = self
      while let parent = view.superview {
        if let split = parent as? NSSplitView { return (split, view) }
        view = parent
      }
      return nil
    }
  }
}
