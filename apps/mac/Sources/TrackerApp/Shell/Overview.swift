/// Whether the app records and what it recorded today, in the few words of the popover.
struct Overview: Equatable {
  /// Where the button leads.
  enum Action: Equatable {
    /// To the confirmation of this change of the plugin.
    case change(PluginAction)
    case details
    /// To what is missing, which takes the problem away.
    case review

    var title: String {
      switch self {
      case .change(let action): "\(action.verb) plugin…"
      case .details: "Show details…"
      case .review: "Review…"
      }
    }
  }

  /// One thing that is wrong, with the one thing to do about it.
  struct Problem: Equatable {
    let text: String
    let action: Action
    /// Why this build may not do it.
    var refusal: String?
  }

  let indicator: RecordingIndicator
  let title: String
  /// Below the title when nothing is wrong.
  var detail: String?
  var problem: Problem?
  let ribbon: Ribbon

  static let checking = Overview(
    indicator: .checking, title: RecordingIndicator.checking.label, detail: "Asking opencode", ribbon: .resting())
}
