import SwiftUI

struct ConfigLineView: View {
  private enum Place { case first, second, action }

  let words: NoticeWords?
  var takenBack: NoticeWords?
  var banner: Banner?
  var isActing = false
  let leads: Bool
  let act: (NoticeWords.Action) -> Void
  @FocusState private var focus: Place?
  @State private var pressed: NoticeWords.Action?
  @Environment(\.isSeen) private var isSeen

  var body: some View {
    VStack(alignment: .leading, spacing: NoticeLook.spacing) {
      // One place for the notice and for what was taken back, because only words that already show can take the focus.
      block(takenBack ?? words, .first, banner: takenBack == nil ? banner : nil)
      if takenBack != nil {
        if let words { block(words, .second, banner: banner) } else if let banner { BannerView(banner: banner) }
      }
    }
    .monospacedDigit()
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Configuration")
    .onChange(of: isSeen) { if !isSeen { focus = nil } }
    .onChange(of: isActing) { if !isActing, pressed == words?.action { pressed = nil } }
    // macOS would give the focus of the button that is gone to the next one, and a second press would leave the popover.
    .onChange(of: words?.action) { gone, action in
      let wasInUse = focus == .action || pressed != nil && pressed == gone
      if wasInUse, takenBack != nil || action == nil { focus = .first }
      pressed = nil
    }
  }

  @ViewBuilder private func block(_ words: NoticeWords?, _ place: Place, banner: Banner?) -> some View {
    VStack(alignment: .leading, spacing: Look.Popover.lineGap) {
      if let words {
        Text(words.text)
          .fontWeight(.medium)
          .accessibilityAddTraits(.isHeader)
        ForEach([words.issue, words.detail].compactMap(\.self), id: \.self) {
          Text($0).foregroundStyle(.secondary)
        }
      } else if let banner {
        BannerView(banner: banner)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    // At the opening macOS gives the focus to the first control, so the words come before a button that writes.
    .focusable(words?.action?.takesReturn != true, interactions: .activate)
    .focused($focus, equals: place)
    if let words { rest(of: words, banner: banner) }
  }

  @ViewBuilder private func rest(of words: NoticeWords, banner: Banner?) -> some View {
    if !words.changes.isEmpty { ChangeList(changes: words.changes) }
    if let technical = words.technical { TechnicalDetails(text: technical) }
    if let caution = words.caution {
      Text(caution)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    if let banner { BannerView(banner: banner) }
    if let action = words.action {
      button(action)
        .controlSize(.large)
        .disabled(isActing)
        .focused($focus, equals: .action)
        .id(action)
    } else if let heldBack = words.heldBack {
      Text(heldBack)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func press(_ action: NoticeWords.Action) {
    pressed = action
    act(action)
  }

  @ViewBuilder private func button(_ action: NoticeWords.Action) -> some View {
    if leads && action.takesReturn {
      PrimaryButton(title: action.title, fills: true) { press(action) }
    } else {
      Button {
        press(action)
      } label: {
        Text(action.title).frame(maxWidth: .infinity)
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.capsule)
    }
  }
}

private struct ChangeList: View {
  let changes: [String]

  var body: some View {
    ScrollView {
      Group {
        // A lazy stack guesses its height, so it stands only where any entries fill the largest height.
        if changes.count < NoticeLook.entriesThatFillTheList {
          VStack(alignment: .leading, spacing: NoticeLook.changeGap) { entries }
        } else {
          LazyVStack(alignment: .leading, spacing: NoticeLook.changeGap) { entries }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .scrollBounceBehavior(.basedOnSize)
    .scrollIndicatorsFlash(onAppear: true)
    .frame(maxHeight: NoticeLook.listHeight)
    .fixedSize(horizontal: false, vertical: true)
  }

  private var entries: some View {
    ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
      Text(change).fixedSize(horizontal: false, vertical: true)
    }
  }
}

#if DEBUG
  extension NoticeWords {
    static let previewStartFailed = NoticeWords(
      text: "The configuration could not be loaded.", technical: "The folder “tended” could not be made.",
      action: .tryStart)
    static let previewLookProblem = NoticeWords(
      text: "The configuration file could not be read", action: .tryLook)
    static let previewConflict = NoticeWords(
      text: "The file was edited before the app could write its change",
      issue: "Line 12: The rate is not an amount.",
      detail: "Copy your edit, remove the file, wait for the app to write it again, then edit the new file.",
      action: .showFile)
    static let previewInvalidFile = NoticeWords(
      text: "The configuration file has an error", issue: "Line 12: The rate is not an amount.",
      caution: "Restoring loses the present text of the file.", action: .restore(.text(sha256: "")))
    static let previewWriteFailed = NoticeWords(
      text: "The configuration file could not be written", action: .writeAgain)
    static let previewNotice = previewNotice(changes: 2)
    static let previewLongNotice = previewNotice(changes: 10)

    static let previewCaution = previewNotice(
      changes: 1,
      caution: "Undo also takes back the later edits of comments. Undo replaces the file with the starter file.")
    static let previewTakenBack = NoticeWords(
      text: "Change undone", detail: "The file now holds the starter file.",
      changes: ["client-1, rate: 100 → 110"])

    private static func previewNotice(changes: Int, caution: String? = nil) -> NoticeWords {
      NoticeWords(
        text: "Configuration changed", detail: "From 15 Jan 2026",
        changes: (1...changes).map { "client-\($0), rate: \(90 + 10 * $0) → \(100 + 10 * $0)" }, caution: caution,
        action: .undo(version: 2, versionInForce: 2))
    }
  }

  private struct LinePreview: View {
    var words: NoticeWords?
    var takenBack: NoticeWords?
    let scheme: ColorScheme

    var body: some View {
      ConfigLineView(words: words, takenBack: takenBack, leads: true) { _ in }
        .padding(Look.Popover.padding)
        .frame(width: Look.Popover.width)
        .preferredColorScheme(scheme)
    }
  }

  #Preview("Failed start, dark") { LinePreview(words: .previewStartFailed, scheme: .dark) }
  #Preview("Failed start, light") { LinePreview(words: .previewStartFailed, scheme: .light) }
  #Preview("Problem of a look, dark") { LinePreview(words: .previewLookProblem, scheme: .dark) }
  #Preview("Problem of a look, light") { LinePreview(words: .previewLookProblem, scheme: .light) }
  #Preview("Conflict, dark") { LinePreview(words: .previewConflict, scheme: .dark) }
  #Preview("Conflict, light") { LinePreview(words: .previewConflict, scheme: .light) }
  #Preview("Invalid file, dark") { LinePreview(words: .previewInvalidFile, scheme: .dark) }
  #Preview("Invalid file, light") { LinePreview(words: .previewInvalidFile, scheme: .light) }
  #Preview("Failed write, dark") { LinePreview(words: .previewWriteFailed, scheme: .dark) }
  #Preview("Failed write, light") { LinePreview(words: .previewWriteFailed, scheme: .light) }
  #Preview("Notice, dark") { LinePreview(words: .previewNotice, scheme: .dark) }
  #Preview("Notice, light") { LinePreview(words: .previewNotice, scheme: .light) }
  #Preview("Notice of ten changes") { LinePreview(words: .previewLongNotice, scheme: .dark) }
  #Preview("Notice with a caution, dark") { LinePreview(words: .previewCaution, scheme: .dark) }
  #Preview("Notice with a caution, light") { LinePreview(words: .previewCaution, scheme: .light) }
  #Preview("Taken back, dark") { LinePreview(takenBack: .previewTakenBack, scheme: .dark) }
  #Preview("Taken back, light") { LinePreview(takenBack: .previewTakenBack, scheme: .light) }
  #Preview("Taken back above a failed write") {
    LinePreview(words: .previewWriteFailed, takenBack: .previewTakenBack, scheme: .dark)
  }
#endif
