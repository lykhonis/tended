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
  static let error = PopoverRowSign(symbol: Look.Symbol.error, needsOwner: true)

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
  var label: String?
  var keys: Set<KeyEquivalent> = [.space, .return]
  let isDisabled: Bool
  let act: () -> Void
  @FocusState private var isFocused: Bool
  @Environment(\.isSeen) private var isSeen

  var body: some View {
    button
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
      .onKeyPress(keys: keys, phases: .down) { _ in
        act()
        return .handled
      }
  }

  @ViewBuilder private var button: some View {
    if let label {
      Button(title, action: act).accessibilityLabel(label).help(label)
    } else {
      Button(title, action: act)
    }
  }
}

extension EnvironmentValues {
  @Entry var stillAfterAMove = Duration.clickPause(doubleClickInterval: NSEvent.doubleClickInterval)
}

extension Duration {
  static func clickPause(doubleClickInterval: TimeInterval) -> Duration {
    min(.seconds(doubleClickInterval), .milliseconds(500))
  }
}

extension View {
  /// After each change of `item`, a click that was meant for what stood there before presses nothing.
  func stillAfterAMove(of item: some Equatable) -> some View { modifier(StillAfterAMove(item: item)) }
}

private struct StillAfterAMove<Item: Equatable>: ViewModifier {
  let item: Item
  @State private var hasMoved = false
  @Environment(\.stillAfterAMove) private var still
  @Environment(\.isSeen) private var isSeen

  func body(content: Content) -> some View {
    content
      .allowsHitTesting(!hasMoved)
      .onChange(of: item) { if isSeen { hasMoved = true } }
      .task(id: item) { if (try? await Task.sleep(for: still)) != nil { hasMoved = false } }
  }
}
