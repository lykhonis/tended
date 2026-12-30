import SwiftUI

/// The popover: one block for each thing it tells, then the way to everything else.
struct PopoverView: View {
  let model: AppModel
  let quit: () -> Void
  @Environment(\.openSettings) private var openSettings
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    PopoverBody(
      overview: model.overview, sessions: model.sessions, importLine: model.importLine, solve: solve,
      showRecording: { show(.recording) }, settings: { show(nil) }, quit: quit
    )
    // A task of the view would end when the popover closes.
    .whileSeen(
      opened: { Task.immediate { await model.popoverOpened() } }, closed: model.popoverClosed,
      // Without new activity only the clock moves the ribbon.
      everyHalfMinute: { await model.refresh() })
  }

  private func solve(_ action: Overview.Action) {
    show(.recording) { await model.solve(action) }
  }

  /// `nil` leaves the pane that was open last. The window opens as part of the click,
  /// because macOS lets an app come to the front only for something the user does.
  private func show(_ pane: SettingsPane?, then next: @escaping () async -> Void = {}) {
    if let pane { model.settings.pane = pane }
    dismiss()
    openSettings()
    Task {
      await SettingsWindow.bringForward(remembersPlace: model.build.mayWritePreferences)
      await next()
    }
  }
}

struct PopoverBody: View {
  let overview: Overview
  let sessions: SessionsModel?
  let importLine: ImportLineModel?
  let solve: (Overview.Action) -> Void
  let showRecording: () -> Void
  let settings: () -> Void
  let quit: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Look.Popover.spacing) {
      OverviewView(overview: overview, solve: solve)
      if let sessions { SessionsView(model: sessions, importLine: importLine, showRecording: showRecording) }
      Divider()
      PopoverFooter(settings: settings, quit: quit)
    }
    .padding(Look.Popover.padding)
    .frame(width: Look.Popover.width)
    .background { StateWash(indicator: overview.indicator) }
  }
}

/// The state as a headline, the day as a ribbon, and what needs the owner.
struct OverviewView: View {
  let overview: Overview
  let solve: (Overview.Action) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(alignment: .leading, spacing: Look.Popover.spacing) {
      VStack(alignment: .leading, spacing: Look.Popover.lineGap) {
        Text(overview.title)
          .font(Look.Popover.title)
          .accessibilityAddTraits(.isHeader)
        if let line = overview.problem?.text ?? overview.detail {
          Text(line)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .contentTransition(.opacity)
      ActivityRibbon(ribbon: overview.ribbon, indicator: overview.indicator)
      if let problem = overview.problem {
        PrimaryButton(title: problem.action.title, fills: true) { solve(problem.action) }
          .controlSize(.large)
          .disabled(problem.refusal != nil)
        if let refusal = problem.refusal {
          Text(refusal)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .animation(Look.change(reduceMotion: reduceMotion), value: overview)
  }
}

/// The colour of the state, coming in from the corner of the headline.
private struct StateWash: View {
  let indicator: RecordingIndicator
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var body: some View {
    if !reduceTransparency {
      Palette.wash(indicator.color, radius: Look.Popover.wash)
        .opacity(indicator == .checking ? 0 : 1)
        .animation(Look.change(reduceMotion: reduceMotion), value: indicator)
        .accessibilityHidden(true)
    }
  }
}
