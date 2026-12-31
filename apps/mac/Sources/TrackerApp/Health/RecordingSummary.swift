import TrackerCore
import TrackerSetup
import TrackerStore

/// What installing would do in the current state.
enum PluginAction: Sendable, Equatable {
  case install, repair, update

  var verb: String {
    switch self {
    case .install: "Install"
    case .repair: "Repair"
    case .update: "Update"
    }
  }

  /// Whether a folder of the plugin is there already.
  var isReinstall: Bool { self != .install }
}

/// A recording state in words, with what the owner can do about it.
struct RecordingSummary: Equatable {
  let title: String
  /// `nil` when there is nothing to explain.
  var detail: Explanation?
  var action: PluginAction?
  var canRemove = false
  /// Whether the owner may have solved it in opencode, which the app does not notice by itself.
  var canCheckAgain = false

  private static let reloadStep = "Type /reload in opencode, then check again."

  static func of(_ state: RecordingState, paths: AppPaths, foreignFolder: String?) -> RecordingSummary {
    switch state {
    case .recording: RecordingSummary(title: "Recording", canRemove: true)
    case .ready:
      RecordingSummary(
        title: "Ready", detail: Explanation(text: "Recording starts with the next opencode session."), canRemove: true)
    case .plugin(let health): of(health, foreignFolder: foreignFolder)
    case .spoolFolder(.notWritable):
      RecordingSummary(
        title: "Storage folder not writable",
        detail: Explanation(text: "Allow writing to the app’s storage folder.", folder: paths.spool), canRemove: true)
    case .spoolFolder:
      RecordingSummary(
        title: "Storage folder missing", detail: Explanation(text: "Quit and open the app again to create it."),
        canRemove: true)
    case .notWriting:
      RecordingSummary(
        title: "Plugin not writing",
        detail: Explanation(text: "opencode has loaded the plugin, but it records nothing."),
        canRemove: true, canCheckAgain: true)
    }
  }

  /// The records could not be opened, so nothing is recorded.
  static func ofOpening(_ error: any Error) -> RecordingSummary {
    if error is NewerDatabaseError {
      return RecordingSummary(
        title: "Update the app",
        detail: Explanation(
          text: "A newer version of the app has changed the records. Nothing is recorded until this one is updated."))
    }
    return RecordingSummary(
      title: "The records could not be opened", detail: .of(error, otherwise: "Quit and open the app again."))
  }

  private static func of(_ health: PluginHealth, foreignFolder: String?) -> RecordingSummary {
    switch health {
    case .notInstalled:
      RecordingSummary(
        title: "Plugin not installed", detail: Explanation(text: "opencode needs a plugin to record your time."),
        action: .install)
    case .foreignFolder:
      RecordingSummary(
        title: "Folder name taken",
        detail: Explanation(text: Explanation.placeInUse, folder: foreignFolder))
    case .damaged:
      RecordingSummary(
        title: "Plugin damaged", detail: Explanation(text: "Repair the plugin to record again."), action: .repair,
        canRemove: true)
    case .outdated:
      RecordingSummary(
        title: "Plugin outdated", detail: Explanation(text: "Update the plugin to match this app."),
        action: .update, canRemove: true)
    case .installed, .notAsked, .loading, .notLoaded:
      RecordingSummary(
        title: "Plugin not loaded",
        detail: Explanation(text: Self.reloadStep),
        canRemove: true, canCheckAgain: true)
    case .loadFailed(let message):
      RecordingSummary(
        title: "Plugin failed to load",
        detail: Explanation(
          text: "opencode could not start the plugin. \(Self.reloadStep)",
          technical: message),
        canRemove: true, canCheckAgain: true)
    }
  }
}
