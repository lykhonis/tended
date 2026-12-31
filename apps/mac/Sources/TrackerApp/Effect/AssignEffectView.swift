import SwiftUI

struct AssignEffectView: View {
  let state: AssignEffect.State
  let failure: Explanation?
  var isAssignPrimary = true
  let assign: () -> Void
  let cancel: () -> Void
  let undo: () -> Void

  var body: some View {
    let block = EffectBlock(state, failure: failure, isAssignPrimary: isAssignPrimary)
    VStack(alignment: .leading, spacing: EffectLook.gap) {
      if let title = block.title {
        Text(title)
          .fontWeight(.medium)
          .lineLimit(1)
          .accessibilityAddTraits(.isHeader)
      }
      if let banner = block.banner { BannerView(banner: Banner(explanation: banner, isError: true)) }
      switch block.content {
      case .nothing:
        if !block.actions.isEmpty { actions(of: block) }
      case .placeholder:
        EffectSummaryView(summary: .placeholder)
          .redacted(reason: .placeholder)
          .accessibilityElement()
          .accessibilityLabel("Calculating")
        actions(of: block)
      case .effect(let summary):
        EffectSummaryView(summary: summary)
        actions(of: block)
      case .assigned:
        HStack {
          Text("Assigned").foregroundStyle(.secondary)
          actions(of: block)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func actions(of block: EffectBlock) -> some View {
    EffectActions(block: block) { action in
      switch action {
      case .assign: assign()
      case .cancel: cancel()
      case .undo: undo()
      }
    }
  }
}

private struct EffectSummaryView: View {
  let summary: EffectSummary

  var body: some View {
    VStack(alignment: .leading, spacing: EffectLook.gap) {
      if summary.changesNothing {
        Text("Nothing changes")
          .foregroundStyle(.secondary)
          .frame(height: EffectLook.row)
      } else if !summary.rows.isEmpty {
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(summary.rows) { EffectRowView(row: $0) }
          }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicatorsFlash(onAppear: true)
        .frame(height: min(CGFloat(summary.rows.count) * EffectLook.row, EffectLook.largestList))
      }
      VStack(alignment: .leading, spacing: EffectLook.lineGap) {
        Text(PlaceWords.noClient)
        EffectFigures(figures: summary.withoutClient)
      }
      .accessibilityElement(children: .combine)
    }
  }
}

private struct EffectRowView: View {
  let row: EffectRow

  var body: some View {
    VStack(alignment: .leading, spacing: EffectLook.lineGap) {
      HStack {
        Text(row.name)
        Spacer(minLength: 0)
        Text(row.day)
          .font(.callout)
          .foregroundStyle(.secondary)
          .fixedSize()
      }
      HStack {
        if row.hoursChange {
          EffectFigures(figures: row.hours)
        } else {
          Text("Hours unchanged")
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        if row.isInSavedReport {
          Image(systemName: EffectLook.Symbol.inSavedReport)
            .font(.callout)
            .foregroundStyle(.secondary)
            .help("In a saved report")
            .accessibilityLabel("In a saved report")
        }
      }
    }
    .lineLimit(1)
    .monospacedDigit()
    .frame(height: EffectLook.row, alignment: .top)
    .accessibilityElement(children: .combine)
  }
}

private struct EffectFigures: View {
  let figures: [EffectFigure]

  var body: some View {
    HStack(spacing: EffectLook.figureGap) {
      ForEach(figures, id: \.who) { figure in
        Text(figure.text)
          .accessibilityLabel(figure.spoken)
      }
    }
    .font(.callout)
    .foregroundStyle(.secondary)
    .lineLimit(1)
    .minimumScaleFactor(EffectLook.smallestFigure)
    .monospacedDigit()
    .fixedSize(horizontal: false, vertical: true)
  }
}

private struct EffectActions: View {
  let block: EffectBlock
  let act: (EffectBlock.Action) -> Void

  var body: some View {
    ZStack(alignment: .trailing) {
      EffectButton(action: .cancel, isPrimary: false) {}
        .hidden()
      if let progress = block.progress {
        ProgressView().controlSize(.small).accessibilityLabel(progress)
      }
      GlassEffectContainer {
        HStack(spacing: EffectLook.buttonGap) {
          ForEach(block.actions.reversed(), id: \.self) { action in
            EffectButton(action: action, isPrimary: action == block.primary) { act(action) }
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .trailing)
  }
}

private struct EffectButton: View {
  let action: EffectBlock.Action
  let isPrimary: Bool
  let act: () -> Void

  var body: some View {
    if isPrimary {
      PrimaryButton(title: action.title, fill: Palette.goAhead, action: act)
    } else {
      Button(action.title, action: act)
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
    }
  }
}
