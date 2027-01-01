import SwiftUI

/// The popover: one block for each thing it tells, then the way to everything else.
struct PopoverView: View {
  let model: AppModel
  let quit: () -> Void
  @Environment(\.openSettings) private var openSettings
  @Environment(\.openWindow) private var openWindow
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    PopoverBody(
      overview: model.overview, sessions: model.sessions, importLine: model.importLine,
      configNotice: model.configNotice, solve: solve, showRecording: { show(.recording) }, openTimeline: showTimeline,
      settings: { show(nil) }, quit: quit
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

  private func showTimeline() {
    open {
      openWindow(id: MainWindow.id)
    } then: {
      await MainWindow.bringForward()
    }
  }

  /// `nil` leaves the pane that was open last.
  private func show(_ pane: SettingsPane?, then next: @escaping () async -> Void = {}) {
    if let pane { model.settings.pane = pane }
    open {
      openSettings()
    } then: {
      await SettingsWindow.bringForward(remembersPlace: model.build.mayWritePreferences)
      await next()
    }
  }

  // Opened as part of the click, because macOS lets an app come to the front only for something the user does.
  private func open(_ window: () -> Void, then bringForward: @escaping () async -> Void) {
    dismiss()
    window()
    Task { await bringForward() }
  }
}

struct PopoverBody: View {
  let overview: Overview
  let sessions: SessionsModel?
  let importLine: ImportLineModel?
  let configNotice: NoticeModel?
  let solve: (Overview.Action) -> Void
  let showRecording: () -> Void
  let openTimeline: () -> Void
  let settings: () -> Void
  let quit: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Look.Popover.spacing) {
      VStack(alignment: .leading, spacing: 0) {
        OverviewView(overview: overview, solve: solve)
          .padding(
            .bottom,
            sessions == nil && configNotice?.shown == nil && configNotice?.shownCaptureReview == nil
              ? 0 : Look.Popover.spacing)
        if let configNotice {
          ConfigLineView(
            shown: configNotice.shown, isActing: configNotice.isActing, leads: overview.problem == nil
          ) { action in
            Task { await configNotice.act(action) }
          }
          CaptureReviewView(model: configNotice.captureReview, shown: configNotice.shownCaptureReview)
        }
        if let sessions { SessionsView(model: sessions, importLine: importLine, showRecording: showRecording) }
      }
      Divider()
      PopoverFooter(openTimeline: openTimeline, settings: settings, quit: quit)
    }
    .stillAfterAMove(of: configNotice?.shown)
    .stillAfterAMove(of: configNotice?.shownCaptureReview)
    .padding(Look.Popover.padding)
    .frame(width: Look.Popover.width)
    .background { StateWash(indicator: overview.indicator, radius: Look.Popover.wash) }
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
