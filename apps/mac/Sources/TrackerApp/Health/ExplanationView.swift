import SwiftUI

/// The words, then the way to the folder, and what was said technically only when asked for.
struct ExplanationView: View {
  let explanation: Explanation

  static func show(folder: String) {
    NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: folder)])
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Look.Settings.spacing) {
      Text(explanation.text)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      if let folder = explanation.folder {
        Button("Show in Finder") { Self.show(folder: folder) }
      }
      if let technical = explanation.technical {
        DisclosureGroup("Details") {
          Text(technical)
            .font(.callout.monospaced())
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }
  }
}
