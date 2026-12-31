import SwiftUI

/// The words, then the way to the folder, and what was said technically only when asked for.
struct ExplanationView: View {
  let explanation: Explanation

  static func show(path: String) {
    NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Look.Settings.spacing) {
      Text(explanation.text)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      if let folder = explanation.folder {
        Button("Show in Finder") { Self.show(path: folder) }
      }
      if let technical = explanation.technical { TechnicalDetails(text: technical) }
    }
  }
}

struct TechnicalDetails: View {
  let text: String

  var body: some View {
    DisclosureGroup("Details") {
      Text(text)
        .font(.callout.monospaced())
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
