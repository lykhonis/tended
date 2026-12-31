import SwiftUI
import TrackerCollect
import TrackerCore

struct ImportBlock: View {
  let model: ImportLineModel
  let showRecording: () -> Void
  @Environment(\.isSeen) private var isSeen
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let block = model.block {
        ImportRow(block: block, isStarting: model.isStarting, act: act)
          .padding(.bottom, ImportLook.gapBelow)
          .transition(.opacity)
      }
    }
    .animation(model.isSettled ? ImportLook.change(reduceMotion: reduceMotion) : nil, value: model.block)
    .task(id: isSeen) { if isSeen { await model.follow() } }
    .onChange(of: isSeen) { if !isSeen { model.popoverClosed() } }
  }

  private func act(_ action: ImportLine.Action) {
    switch action {
    case .show:
      model.resultWasShown()
      showRecording()
    case .tryAgain: Task { await model.tryAgain() }
    }
  }
}

private struct ImportRow: View {
  let block: ImportLine
  let isStarting: Bool
  let act: (ImportLine.Action) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ImportHeader(block: block, isStarting: isStarting, act: act)
      if !block.isLow { ImportedLines(block: block) }
    }
    .frame(
      width: Look.Session.width, height: block.isLow ? Look.Session.closedRow : ImportLook.height, alignment: .top
    )
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Import")
  }
}

private struct ImportHeader: View {
  let block: ImportLine
  let isStarting: Bool
  let act: (ImportLine.Action) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Look.Session.strokeGap) {
      HStack(alignment: .firstTextBaseline, spacing: ImportLook.buttonGap) {
        words
        if let action = block.action { ImportButton(action: action, isStarting: isStarting) { act(action) } }
      }
      ImportStroke(block: block)
    }
    .padding(.vertical, Look.Session.padding)
    .frame(height: Look.Session.closedRow)
  }

  private var words: some View {
    HStack(alignment: .top, spacing: Look.Session.gap) {
      ImportSign(stage: block.stage)
        .padding(.top, Look.Session.signInset)
      VStack(alignment: .leading, spacing: Look.Session.textGap) {
        Text(block.headline)
          .fontWeight(.medium)
          .contentTransition(.opacity)
        HStack(spacing: Look.Session.gap) {
          Text(block.count ?? " ")
            .contentTransition(.identity)
          Spacer(minLength: 0)
          Text(block.timeLeft ?? "")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
      }
      .lineLimit(1)
      .monospacedDigit()
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(block.headline)
    .accessibilityValue([block.label, block.timeLeft].compactMap(\.self).joined(separator: ", "))
  }
}

private struct ImportSign: View {
  let stage: ImportLine.Stage

  var body: some View {
    Image(systemName: symbol)
      .font(.callout.weight(.semibold))
      .foregroundStyle(stage == .failed ? AnyShapeStyle(Palette.amber) : AnyShapeStyle(.secondary))
      .frame(width: Look.Session.signWidth, height: Look.Session.sign)
      .accessibilityHidden(true)
  }

  private var symbol: String {
    switch stage {
    case .listing, .reading: ImportLook.Symbol.running
    case .finished: ImportLook.Symbol.finished
    case .failed: Look.Symbol.error
    }
  }
}

private struct ImportStroke: View {
  let block: ImportLine
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let bars = ActivityDay.halfHours
    let filled = (0..<bars).map { max(0, min(1, block.part * Double(bars) - Double($0))) }
    SessionStroke(bars: filled, signal: block.action == nil ? .running : .done)
      .overlay { if block.stage == .listing && !reduceMotion { MovingBand() } }
  }
}

private struct ImportedLines: View {
  let block: ImportLine

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(block.lines) { line in
        HStack(spacing: Look.Session.gap) {
          Text(line.title)
            .foregroundStyle(line.id == block.lines.first?.id ? .primary : .secondary)
          Spacer(minLength: 0)
          Text(line.day)
            .foregroundStyle(.secondary)
            .fixedSize()
        }
        .frame(height: Look.Session.line)
        .geometryGroup()
        .accessibilityElement(children: .combine)
        .transition(.opacity)
      }
      if block.action == nil {
        ForEach(block.lines.count..<max(block.lines.count, ImportProgress.mostRecent), id: \.self) { _ in
          HStack {
            Text("The title of a session")
            Spacer(minLength: 0)
            Text("1 Jan 2026")
          }
          .redacted(reason: .placeholder)
          .frame(height: Look.Session.line)
          .accessibilityHidden(true)
          .transition(.opacity)
        }
      }
    }
    .font(.callout)
    .lineLimit(1)
    .monospacedDigit()
    .padding(.leading, Look.Session.textIndent)
    .frame(height: ImportLook.height - Look.Session.closedRow, alignment: .top)
    .clipped()
  }
}

private struct ImportButton: View {
  let action: ImportLine.Action
  let isStarting: Bool
  let act: () -> Void
  @FocusState private var isFocused: Bool
  @Environment(\.isSeen) private var isSeen

  var body: some View {
    Button(action.title, action: act)
      .disabled(isStarting)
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
