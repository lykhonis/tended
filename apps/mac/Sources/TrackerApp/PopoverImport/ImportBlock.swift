import SwiftUI
import TrackerCollect
import TrackerCore

struct ImportBlock: View {
  let model: ImportLineModel
  let showRecording: () -> Void
  @Environment(\.isSeen) private var isSeen

  var body: some View {
    PopoverRowPlace(item: model.block, isSettled: model.isSettled) {
      ImportRow(block: $0, isStarting: model.isStarting, act: act)
    }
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
      HStack(alignment: .firstTextBaseline, spacing: Look.Row.buttonGap) {
        words
        if let action = block.action {
          PopoverRowButton(title: action.title, isDisabled: isStarting) { act(action) }
        }
      }
      ImportStroke(block: block)
    }
    .padding(.vertical, Look.Session.padding)
    .frame(height: Look.Session.closedRow)
  }

  private var words: some View {
    PopoverRowWords(
      sign: PopoverRowSign(symbol: symbol, needsOwner: block.stage == .failed), headline: block.headline
    ) {
      HStack(spacing: Look.Session.gap) {
        Text(block.count ?? " ")
          .contentTransition(.identity)
        Spacer(minLength: 0)
        Text(block.timeLeft ?? "")
      }
    }
    .lineLimit(1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(block.headline)
    .accessibilityValue([block.label, block.timeLeft].compactMap(\.self).joined(separator: ", "))
  }

  private var symbol: String {
    switch block.stage {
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
