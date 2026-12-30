import AppKit
import SwiftUI

@MainActor
final class EditedField {
  fileprivate weak var view: NSView?

  func endEditing() { view?.window?.makeFirstResponder(nil) }
}

struct EditedFieldAnchor: NSViewRepresentable {
  let field: EditedField

  func makeNSView(context: Context) -> NSView { NSView() }
  func updateNSView(_ view: NSView, context: Context) { field.view = view }
}
