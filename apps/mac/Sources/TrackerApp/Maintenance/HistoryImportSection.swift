import SwiftUI

struct HistoryImportSection: View {
  let model: HistoryImportModel
  var isShown = true
  var withoutMotion = false
  let scroll: ScrollViewProxy
  @Namespace private var failureRow
  @Environment(\.accessibilityReduceMotion) private var systemReducesMotion

  var body: some View {
    Section {
      if let running = model.running {
        RunningImportView(running: running, reduceMotion: reduceMotion)
      } else {
        HStack(spacing: Look.Settings.gap) {
          LastImportView(model: model)
          Spacer()
          Button("Import history…", action: model.askForDays)
            .disabled(!model.canImport)
        }
        if let failure = model.failure {
          HStack(alignment: .firstTextBaseline) {
            BannerView(banner: Banner(explanation: failure, isError: true))
            Button("Try again") { Task { await model.tryAgain() } }
              .disabled(!model.canImport)
          }
          .id(failureRow)
        }
        if let skipped = model.last?.skipped, !skipped.isEmpty {
          DisclosureGroup("Some sessions were skipped") {
            ForEach(skipped) { LabeledContent($0.reason, value: $0.count).monospacedDigit() }
          }
        }
      }
      if let problem = model.problem { BannerView(banner: Banner(explanation: problem, isError: true)) }
    }
    .onChange(of: model.failure) { if model.failure != nil, model.wasFollowed { showFailure() } }
    .task(id: isShown) { if isShown { await model.follow() } }
    .sheet(isPresented: Binding(get: { model.days != nil }, set: { if !$0 { model.cancelDays() } })) {
      if let days = model.days { ImportDaysView(model: model, days: days) }
    }
  }

  private var reduceMotion: Bool { withoutMotion || systemReducesMotion }

  private func showFailure() {
    Task {
      // The row gets its place only with the next frame.
      try? await Task.sleep(for: Look.untilNextFrame)
      withAnimation(ImportLook.change(reduceMotion: reduceMotion)) { scroll.scrollTo(failureRow) }
    }
  }
}

struct ImportDaysView: View {
  let model: HistoryImportModel
  let days: ImportDays
  @Environment(\.calendar) private var viewersCalendar
  @State private var field = EditedField()

  var body: some View {
    ConfirmationSheet(
      title: "Import history?",
      text: "The sessions opencode has of these days are stored and count in your hours.",
      verb: "Import", cancel: model.cancelDays, confirm: confirm
    ) {
      HStack(spacing: Look.Settings.gap) {
        DatePicker("From", selection: binding(\.from), in: days.possibleFrom, displayedComponents: .date)
        DatePicker("To", selection: binding(\.to), in: days.possibleTo, displayedComponents: .date)
      }
      .environment(\.timeZone, days.zone)
      .environment(\.calendar, calendar)
      .background { EditedFieldAnchor(field: field) }
      .task(id: days.corrections) { await model.waitUntilTheCorrectionIsSeen() }
    }
  }

  // A typed digit shows at once but reaches the model only when the field ends its editing, or most of a second later.
  private func confirm() async {
    field.endEditing()
    await model.confirmDays()
  }

  private var calendar: Calendar {
    var calendar = viewersCalendar
    calendar.timeZone = days.zone
    return calendar
  }

  private func binding(_ day: WritableKeyPath<ImportDays, Date>) -> Binding<Date> {
    Binding(get: { days[keyPath: day] }, set: { model.days?[keyPath: day] = $0 })
  }
}

private struct LastImportView: View {
  let model: HistoryImportModel

  var body: some View {
    VStack(alignment: .leading, spacing: Look.Settings.lineGap) {
      Text(model.last?.result ?? "History")
      if model.problem == nil {
        Text(model.detail ?? HistoryImportModel.noImport)
          .foregroundStyle(.secondary)
          .redacted(reason: model.detail == nil ? .placeholder : [])
          .accessibilityHidden(model.detail == nil)
      }
    }
    .monospacedDigit()
    .accessibilityElement(children: .combine)
  }
}

struct RunningImportView: View {
  let running: RunningImport
  let reduceMotion: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: MaintenanceLook.barGap) {
      HStack {
        Text(running.label)
        Spacer()
        if let timeLeft = running.timeLeft { Text(timeLeft).foregroundStyle(.secondary) }
      }
      .monospacedDigit()
      .accessibilityElement(children: .combine)
      if running.total == nil, reduceMotion {
        bar(0).hidden()
      } else {
        bar(running.total.map { _ in Double(running.done) })
      }
    }
  }

  private func bar(_ done: Double?) -> some View {
    ProgressView(value: done, total: Double(max(running.total ?? 1, 1)))
      // The same bar goes on moving for a while after the total is known.
      .id(done == nil)
      .progressViewStyle(.linear)
      .controlSize(.small)
      .tint(MaintenanceLook.bar)
      .accessibilityLabel("Import")
      .accessibilityValue(running.label)
  }
}
