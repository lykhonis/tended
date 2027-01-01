import SwiftUI

struct SessionsView: View {
  let model: SessionsModel
  let importLine: ImportLineModel?
  let showRecording: () -> Void
  @State private var hidden = HiddenParts(above: false, below: false)
  @State private var position = ScrollPosition()
  @FocusState private var isFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isSeen) private var isSeen
  @Environment(\.openingsWithKey) private var openingsWithKey

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let importLine { ImportBlock(model: importLine, showRecording: showRecording) }
      content
    }
  }

  @ViewBuilder private var content: some View {
    if let list = model.list {
      if list.rows.isEmpty {
        Text("No sessions yet today").foregroundStyle(.secondary)
      } else {
        sessions(list)
      }
    } else if let failure = model.firstReadFailure {
      Text(failure)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    } else {
      SessionsPlaceholder()
    }
  }

  private func sessions(_ list: SessionList) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(list.rows) { item in
          SessionRow(
            item: item, linesWhenOpen: list.open.contains(item.id) ? list.lines(of: item) : nil,
            isMarked: model.marked == item.id, model: model
          )
          .equatable()
          .onHover { if $0 { model.mark(item.id) } }
          .transition(.opacity)
        }
      }
      .padding(.horizontal, Look.Popover.padding)
      .background {
        ListLength(length: list.contentHeight, changed: scrollWithTheOpening)
      }
    }
    .scrollPosition($position)
    .scrollBounceBehavior(.basedOnSize)
    .scrollIndicatorsFlash(onAppear: true)
    .onScrollGeometryChange(for: HiddenParts.self, of: HiddenParts.init) { hidden = $1 }
    .onScrollGeometryChange(for: CGFloat.self, of: \.visibleRect.minY) { model.scrolled(to: $1) }
    .mask { FadingEdges(hidden: hidden) }
    // Both sizes are given, or the popover measures every row to lay itself out.
    .frame(width: Look.Popover.width, height: list.height)
    .animation(model.isSettled ? Look.change(reduceMotion: reduceMotion) : nil, value: list)
    // Up to the edge of the popover, where the scroll bar belongs.
    .padding(.horizontal, -Look.Popover.padding)
    .onHover { if !$0 { model.mark(nil) } }
    .focusable(interactions: [.activate, .edit])
    .focused($isFocused)
    .focusEffectDisabled()
    .onKeyPress(.downArrow) { move(1) }
    .onKeyPress(.upArrow) { move(-1) }
    .onKeyPress(keys: [.space, .return, .rightArrow, .leftArrow], phases: .down) { press($0.key, in: list) }
    .onKeyPress(.tab) { markOnTab() }
    .onChange(of: isFocused) { focusChanged() }
    .onChange(of: isSeen, initial: true) { if isSeen { isFocused = true } }
    .onChange(of: openingsWithKey) { isFocused = true }
    .onScrollPhaseChange { if $1 == .interacting { model.stopFollowingTheOpening() } }
    // At the closing, because scrolling back slows the opening.
    .onChange(of: isSeen) {
      guard !isSeen else { return }
      model.mark(nil)
      model.stopFollowingTheOpening()
      position.scrollTo(edge: .top)
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Sessions of today")
  }

  private func focusChanged() {
    guard isFocused else { return model.mark(nil) }
    // The list has the focus at each opening, and then no row is marked.
    if NSApplication.shared.currentEvent?.type == .keyDown { markForFocus() }
  }

  private func markOnTab() -> KeyPress.Result {
    guard model.marked == nil else { return .ignored }
    markForFocus()
    return .handled
  }

  private func markForFocus() {
    model.markForFocus()
    showMarked()
  }

  private func scrollWithTheOpening(_ length: CGFloat) {
    guard let offset = model.offsetWhileOpening(at: length) else { return }
    position.scrollTo(y: offset)
    guard length == model.list?.contentHeight else { return }
    // The scroll view can be a frame behind, and then it stops where the list ended before.
    Task {
      try? await Task.sleep(for: Look.untilNextFrame)
      if let offset = model.takeOffsetOnceOpen(at: length) { position.scrollTo(y: offset) }
    }
  }

  private func showMarked() {
    guard let marked = model.marked, let list = model.list else { return }
    position.scrollTo(y: list.offset(showing: marked, from: model.offset))
  }

  private func move(_ step: Int) -> KeyPress.Result {
    model.moveMark(by: step)
    showMarked()
    return .handled
  }

  private func press(_ key: KeyEquivalent, in list: SessionList) -> KeyPress.Result {
    guard let marked = model.marked else { return .ignored }
    let isOpen = list.open.contains(marked)
    if (key == .rightArrow && isOpen) || (key == .leftArrow && !isOpen) { return .handled }
    model.toggle(marked)
    return .handled
  }
}

// Animatable, because the scroll view tells only the length at the end and not that of each frame.
private struct ListLength: View, Animatable {
  var length: CGFloat
  let changed: (CGFloat) -> Void

  nonisolated var animatableData: CGFloat {
    get { length }
    set { length = newValue }
  }

  var body: some View { Color.clear.onChange(of: length) { changed(length) } }
}

private struct HiddenParts: Equatable {
  let above: Bool
  let below: Bool

  init(above: Bool, below: Bool) {
    self.above = above
    self.below = below
  }

  init(_ geometry: ScrollGeometry) {
    self.init(above: geometry.visibleRect.minY > 1, below: geometry.visibleRect.maxY < geometry.contentSize.height - 1)
  }
}

private struct FadingEdges: View {
  let hidden: HiddenParts

  var body: some View {
    VStack(spacing: 0) {
      edge(hidden.above, from: .top, to: .bottom)
      Color.black
      edge(hidden.below, from: .bottom, to: .top)
    }
  }

  private func edge(_ isHidden: Bool, from start: UnitPoint, to end: UnitPoint) -> some View {
    SessionLook.fade(from: start, to: end, isOn: isHidden)
      .frame(height: Look.Session.fade)
  }
}

private struct SessionsPlaceholder: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(0..<2, id: \.self) { _ in
        VStack(alignment: .leading, spacing: Look.Session.textGap) {
          Text("The title of a session")
          Text("its folder").font(.callout)
        }
        .padding(.leading, Look.Session.textIndent)
        .padding(.top, Look.Session.padding)
        .frame(height: Look.Session.closedRow, alignment: .top)
      }
    }
    .redacted(reason: .placeholder)
    .accessibilityHidden(true)
  }
}
