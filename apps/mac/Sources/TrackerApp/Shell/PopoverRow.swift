import SwiftUI

/// The place of a row that comes and goes above the sessions of the popover.
struct PopoverRowPlace<Item: Equatable, Row: View>: View {
  let item: Item?
  let isSettled: Bool
  @ViewBuilder let row: (Item) -> Row
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let item {
        row(item)
          .padding(.bottom, Look.Row.gapBelow)
          .transition(.opacity)
      }
    }
    .animation(isSettled ? Look.Row.change(reduceMotion: reduceMotion) : nil, value: item)
  }
}

struct PopoverRowSign: View {
  let symbol: String
  let needsOwner: Bool

  var body: some View {
    Image(systemName: symbol)
      .font(.callout.weight(.semibold))
      .foregroundStyle(needsOwner ? AnyShapeStyle(Palette.amber) : AnyShapeStyle(.secondary))
      .frame(width: Look.Session.signWidth, height: Look.Session.sign)
  }
}

struct PopoverRowWords<Line: View>: View {
  let sign: PopoverRowSign
  let headline: String
  @ViewBuilder let line: Line

  var body: some View {
    HStack(alignment: .top, spacing: Look.Session.gap) {
      sign
        .padding(.top, Look.Session.signInset)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Look.Session.textGap) {
        Text(headline)
          .fontWeight(.medium)
          .contentTransition(.opacity)
        line
          .font(.callout)
          .foregroundStyle(.secondary)
      }
      .monospacedDigit()
    }
  }
}

struct PopoverRowButton: View {
  let title: String
  let isDisabled: Bool
  let act: () -> Void
  @FocusState private var isFocused: Bool
  @Environment(\.isSeen) private var isSeen

  var body: some View {
    Button(title, action: act)
      .disabled(isDisabled)
      .buttonStyle(.glass)
      .buttonBorderShape(.capsule)
      .controlSize(.small)
      .fixedSize()
      .focusable(false)
      .contentShape(.focusEffect, .capsule)
      .focusable(interactions: [.activate, .edit])
      .focused($isFocused)
      .onChange(of: isSeen) { if !isSeen { isFocused = false } }
      .onKeyPress(keys: [.space, .return], phases: .down) { _ in
        act()
        return .handled
      }
  }
}
