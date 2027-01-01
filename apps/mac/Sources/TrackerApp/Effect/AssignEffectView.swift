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
        EffectRows(rows: summary.rows)
      }
      if let withoutClient = summary.withoutClient {
        VStack(alignment: .leading, spacing: EffectLook.lineGap) {
          HStack {
            Text(PlaceWords.noClient)
            Spacer(minLength: 0)
            Text(withoutClient.day)
              .font(.callout)
              .foregroundStyle(.secondary)
              .fixedSize()
          }
          if withoutClient.changes {
            EffectFigures(figures: withoutClient.figures)
          } else {
            Text("Time unchanged")
              .font(.callout)
              .foregroundStyle(.secondary)
          }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
      }
    }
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
