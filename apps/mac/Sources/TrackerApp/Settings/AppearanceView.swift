import SwiftUI

/// The choice of the appearance as three small pages of the almanac. The chosen one has its ribbon filled.
struct AppearanceView: View {
  @Bindable var model: AppearanceModel
  @FocusState private var isFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: Look.Appearance.gap) {
      ForEach(AppearanceChoice.allCases) { choice in
        AppearancePage(choice: choice, isChosen: choice == model.choice, isFocused: isFocused)
          .onTapGesture { model.choice = choice }
      }
    }
    .animation(Look.change(reduceMotion: reduceMotion), value: model.choice)
    // Reached with Tab also when macOS lets Tab reach only text fields and lists.
    .focusable(interactions: [.activate, .edit])
    .focused($isFocused)
    .focusEffectDisabled()
    .onMoveCommand(perform: move)
    .accessibilityRepresentation {
      Picker("Appearance", selection: $model.choice) {
        ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0) }
      }
      .pickerStyle(.radioGroup)
      .labelsHidden()
    }
  }

  private func move(_ direction: MoveCommandDirection) {
    let all = AppearanceChoice.allCases
    guard let index = all.firstIndex(of: model.choice) else { return }
    let next =
      switch direction {
      case .left, .up: index - 1
      case .right, .down: index + 1
      @unknown default: index
      }
    if all.indices.contains(next), next != index { model.choice = all[next] }
  }
}

private struct AppearancePage: View {
  let choice: AppearanceChoice
  let isChosen: Bool
  let isFocused: Bool

  var body: some View {
    ZStack {
      if choice != .dark { side(.light) }
      if choice != .light { side(.dark).mask { choice == .auto ? Palette.dusk : Palette.night } }
    }
    .clipShape(.rect(cornerRadius: Look.Appearance.cornerRadius))
    .overlay {
      RoundedRectangle(cornerRadius: Look.Appearance.cornerRadius)
        .strokeBorder(
          isChosen ? AnyShapeStyle(Palette.fern) : AnyShapeStyle(.separator),
          lineWidth: isChosen ? (isFocused ? Look.Appearance.focusedRing : Look.Appearance.ring) : 1)
    }
    .contentShape(.rect)
  }

  private func side(_ scheme: ColorScheme) -> some View {
    PageSide(title: choice.title, isChosen: isChosen).environment(\.colorScheme, scheme)
  }
}

private struct PageSide: View {
  let title: String
  let isChosen: Bool

  private static let bars = [0, 0, 0.35, 0.6, 0.9, 1, 0.7, 0.3, 0, 0.45, 0.8, 1, 0.9, 0.55, 0, 0, 0, 0]
  private static let current = 13

  var body: some View {
    VStack(alignment: .leading, spacing: Look.Appearance.spacing) {
      Text(title)
        .font(Look.Appearance.title)
        .foregroundStyle(.primary)
      HStack(alignment: .bottom, spacing: 0) {
        ForEach(Self.bars.indices, id: \.self) { index in
          if index > 0 { Spacer(minLength: 0) }
          RibbonBar(
            color: Palette.fern, amount: isChosen ? Self.bars[index] : 0, width: Look.Ribbon.bar,
            height: Look.Appearance.barHeight, marker: isChosen && index == Self.current ? .visible : .hidden)
        }
      }
    }
    .padding(Look.Appearance.padding)
    .background(Palette.page)
  }
}

#if DEBUG
  #Preview("Appearance") {
    Form { AppearanceView(model: AppearanceModel(preferences: MemoryPreferences()) { _ in }) }
      .formStyle(.grouped)
      .frame(width: Look.Settings.width)
  }
#endif
