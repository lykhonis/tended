import SwiftUI

struct Banner: Equatable, Identifiable {
  let explanation: Explanation
  let isError: Bool
  var canDismiss = false

  var id: Explanation { explanation }
}

/// A row of a form. The form gives it its background.
struct BannerView: View {
  let banner: Banner
  var dismiss: () -> Void = {}

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      Image(systemName: banner.isError ? Look.Symbol.error : Look.Symbol.done)
        .foregroundStyle(banner.isError ? Palette.amber : Palette.fern)
        .accessibilityLabel(banner.isError ? "Error" : "Done")
      ExplanationView(explanation: banner.explanation)
      Spacer()
      if banner.canDismiss {
        Button("Dismiss", systemImage: Look.Symbol.dismiss, action: dismiss)
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
      }
    }
  }
}
