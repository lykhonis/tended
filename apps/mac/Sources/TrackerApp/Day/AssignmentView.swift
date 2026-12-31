import SwiftUI
import TrackerCore

struct AssignmentView: View {
  let model: DayModel

  var body: some View {
    let effect = model.effect
    VStack(alignment: .leading, spacing: Look.Popover.spacing) {
      if effect.state != .idle || effect.failure != nil {
        AssignEffectView(
          state: effect.state, failure: effect.failure,
          assign: assign, cancel: model.cancelAssignment,
          undo: { Task.immediate { await model.undoSession() } })
      }
      if let rule = model.ruleOffer.rule {
        Divider()
        RuleOfferView(
          offer: model.ruleOffer, rule: rule, save: { Task.immediate { await model.saveRule() } },
          decline: model.declineRule)
      } else if let withdrawn = model.ruleOffer.withdrawn {
        BannerView(banner: Banner(explanation: withdrawn, isError: true))
      }
    }
    .padding(Look.Popover.padding)
    .frame(width: DayLook.popover)
    .background {
      Button("Undo") { Task.immediate { await model.undo() } }
        .keyboardShortcut("z")
        .disabled(!model.canUndo)
        .opacity(0)
        .accessibilityHidden(true)
    }
  }

  // The Return that chose the client can still be down when the effect comes, and nobody has read it yet.
  private func assign() {
    if let event = NSApplication.shared.currentEvent, event.type == .keyDown, event.isARepeat { return }
    Task.immediate { await model.assignShown() }
  }
}

struct RuleOfferView: View {
  let offer: RuleOfferModel
  let rule: RuleOfferModel.Rule
  let save: () -> Void
  let decline: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: EffectLook.gap) {
      VStack(alignment: .leading, spacing: EffectLook.lineGap) {
        Text("Add folder rule")
          .fontWeight(.medium)
          .accessibilityAddTraits(.isHeader)
        Text("\(FolderName.last(of: rule.folder)) → \(rule.target.name)")
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .help(rule.folder)
          .accessibilityLabel("\(FolderName.last(of: rule.folder)) to \(rule.target.name)")
      }
      if let failure = offer.failure { BannerView(banner: Banner(explanation: failure, isError: true)) }
      CalendarDayPicker(title: "From", day: offer.day, latest: offer.today, choose: offer.choose)
        .fixedSize()
      preview
      if offer.replacesLayout {
        Text("The file’s comments, order and quoting are replaced.")
          .font(.callout)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      HStack(spacing: EffectLook.buttonGap) {
        Spacer(minLength: 0)
        if offer.isSaving { ProgressView().controlSize(.small).accessibilityLabel("Saving") }
        Button("Not now", action: decline)
        if offer.preview == .failed {
          Button("Try again", action: offer.tryAgain)
        } else {
          Button("Add rule", action: save).disabled(!isReady)
        }
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.capsule)
      .disabled(offer.isSaving)
    }
    .disabled(offer.isSaving)
  }

  @ViewBuilder private var preview: some View {
    if case .ready(let effect) = offer.preview {
      let rows = EffectSummary(effect).rows
      if rows.isEmpty {
        Text("No hours change")
          .foregroundStyle(.secondary)
          .frame(height: EffectLook.row)
      } else {
        EffectRows(rows: rows)
      }
    } else {
      EffectRows(rows: EffectSummary.placeholder.rows)
        .redacted(reason: .placeholder)
        .accessibilityElement()
        .accessibilityLabel(offer.preview == .failed ? "Not calculated" : "Calculating")
    }
  }

  private var isReady: Bool { if case .ready = offer.preview { true } else { false } }
}
