import SwiftUI

struct SkillSection: View {
  let model: SkillModel

  var body: some View {
    Section {
      HStack(spacing: Look.Settings.gap) {
        HStack {
          Text("Skill")
          Spacer()
          Text(model.line?.state ?? "Installed")
            .foregroundStyle(.secondary)
            .redacted(reason: model.line == nil ? .placeholder : [])
            .accessibilityHidden(model.line == nil)
        }
        .accessibilityElement(children: .combine)
        if model.isChanging { ProgressView().controlSize(.small).accessibilityLabel("Installing") }
        if model.offersInstall {
          Button("Install skill…") { Task { await model.prepareInstall() } }
            .disabled(!model.canInstall)
        }
      }
      if let detail = model.line?.detail { ExplanationView(explanation: detail) }
      if let path = model.line?.path {
        Text((path as NSString).abbreviatingWithTildeInPath)
          .font(.callout)
          .foregroundStyle(.secondary)
          .textSelection(.enabled)
      }
      if let banner = model.banner { BannerView(banner: banner, dismiss: model.dismissBanner) }
    }
    .sheet(isPresented: Binding(get: { model.confirmation != nil }, set: { if !$0 { model.cancelInstall() } })) {
      if let confirmation = model.confirmation { SkillPlanView(model: model, confirmation: confirmation) }
    }
  }
}

private struct SkillPlanView: View {
  let model: SkillModel
  let confirmation: SkillConfirmation

  var body: some View {
    ConfirmationSheet(
      title: confirmation.title, text: confirmation.change, verb: "Install", isBusy: model.isChanging,
      cancel: model.cancelInstall, confirm: model.confirmInstall
    ) {
      if let replacement = confirmation.replacement {
        Text(replacement)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text(confirmation.note)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      PlanFiles(lines: confirmation.files)
    }
  }
}
