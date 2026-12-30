#if DEBUG
  import SwiftUI
  import TrackerCore

  private struct PreviewLoginItem: LoginItemService {
    let current: LoginItemStatus

    func status() -> LoginItemStatus { current }
    func register() throws {}
    func unregister() throws {}
    func openSettings() {}
  }

  extension AppModel {
    static func preview(
      _ installer: PreviewInstaller = PreviewInstaller(), login: LoginItemStatus = .off,
      pane: SettingsPane = .recording, failure: (any Error)? = nil
    ) -> AppModel {
      let now: @Sendable () -> Int64 = { PreviewDay.time(PreviewStore().day.now) }
      let model = AppModel(
        name: "Tended", paths: AppPaths(bundleName: "Tended", homeDirectory: "/Users/sample"),
        build: BuildMode(isDebug: false, isInSandbox: false),
        login: LoginItemModel(service: PreviewLoginItem(current: login), isAvailable: true),
        preferences: MemoryPreferences(), now: now
      ) {
        if let failure { throw failure }
        return AppServices(
          store: PreviewStore(), installer: installer,
          spoolStatus: { SpoolStatus(folder: .ok, liveServerWriters: 1) }, opencodeProcess: { 1 },
          activity: RecordingActivity(),
          readSpool: { try await Task.sleep(for: .seconds(3600)) },
          watchPresence: { try await Task.sleep(for: .seconds(3600)) })
      }
      model.settings.pane = pane
      return model
    }
  }

  private struct PopoverPreview: View {
    let model: AppModel

    var body: some View { PopoverView(model: model, quit: {}).task { await model.start() } }
  }

  private struct DayPreview: View {
    let model: HealthModel

    var body: some View {
      PopoverBody(overview: model.overview, solve: { _ in }, settings: {}, quit: {}).task { await model.check() }
    }

    init(_ day: PreviewDay, _ installer: PreviewInstaller = PreviewInstaller(), hasProblems: Bool = false) {
      model = .preview(installer, store: PreviewStore(hasProblems: hasProblems, day: day))
    }
  }

  private struct SettingsPreview: View {
    let model: AppModel

    var body: some View { SettingsView(model: model).task { await model.start() } }
  }

  #Preview("Popover, no data") { DayPreview(.empty) }
  #Preview("Popover, first minutes") { DayPreview(.firstMinutes) }
  #Preview("Popover, day with a gap") { DayPreview(.gap) }
  #Preview("Popover, long day") { DayPreview(.long) }
  #Preview("Popover, not recording") { DayPreview(.gap, PreviewInstaller(health: .damaged)) }
  #Preview("Popover, activity missing") { DayPreview(.long, hasProblems: true) }
  #Preview("Popover, checking") { PopoverPreview(model: .preview(PreviewInstaller(checks: false))) }
  #Preview("Popover, not installed") { PopoverPreview(model: .preview(PreviewInstaller(health: .notInstalled))) }
  #Preview("Popover, failed to load") {
    PopoverPreview(model: .preview(PreviewInstaller(health: .loadFailed(message: "no such export"))))
  }
  #Preview("Popover, no database") { PopoverPreview(model: .preview(failure: OpencodeError.timedOut)) }
  #Preview("Settings, recording") { SettingsPreview(model: .preview()) }
  #Preview("Settings, general") { SettingsPreview(model: .preview(login: .on, pane: .general)) }
  #Preview("Settings, approval needed") { SettingsPreview(model: .preview(login: .needsApproval, pane: .general)) }
  #Preview("Settings, no database") { SettingsPreview(model: .preview(failure: OpencodeError.timedOut)) }
#endif
