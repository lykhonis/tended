import SwiftUI

struct ConfigLineView: View {
  fileprivate enum Place { case first, second, action }

  let shown: ShownNotice?
  var isActing = false
  let leads: Bool
  let act: (NoticeWords.Action) -> Void
  @FocusState private var focus: Place?
  @State private var pressed: NoticeWords.Action?
  @State private var isSettled = false
  @Environment(\.isSeen) private var isSeen

  var body: some View {
    PopoverRowPlace(item: shown, isSettled: isSettled) { shown in
      VStack(alignment: .leading, spacing: 0) {
        // One place for the notice and for what was taken back, because only words that already show can take the focus.
        row(shown.takenBack ?? shown.words, .first, banner: shown.takenBack == nil ? shown.banner : nil)
        if shown.takenBack != nil {
          if let words = shown.words {
            row(words, .second, banner: shown.banner)
          } else if let banner = shown.banner {
            RefusalLine(banner: banner)
          }
        }
      }
      .frame(width: Look.Session.width, alignment: .leading)
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Configuration")
    }
    .task(id: isSeen) {
      isSettled = false
      guard isSeen, (try? await Task.sleep(for: Look.untilNextFrame)) != nil else { return }
      isSettled = true
    }
    .onChange(of: isSeen) { if !isSeen { focus = nil } }
    .onChange(of: isActing) { if !isActing, pressed == shown?.words?.action { pressed = nil } }
    // macOS would give the focus of the button that is gone to the next one, and a second press would act there.
    .onChange(of: shown?.words?.action) { gone, action in
      let wasInUse = focus == .action || pressed != nil && pressed == gone
      if wasInUse, shown?.takenBack != nil || action == nil { focus = shown == nil ? nil : .first }
      pressed = nil
    }
  }

  private func row(_ words: NoticeWords?, _ place: Place, banner: Banner?) -> some View {
    VStack(alignment: .leading, spacing: NoticeLook.spacing) {
      HStack(alignment: .firstTextBaseline, spacing: Look.Row.buttonGap) {
        header(words, place, banner: banner)
        if let action = words?.action {
          button(action)
            .padding(.vertical, -NoticeLook.buttonOverhang)
            .focused($focus, equals: .action)
            .id(action)
        }
      }
      if let words { NoticeLines(words: words, banner: banner) }
    }
    .padding(.vertical, Look.Session.padding)
  }

  private func header(_ words: NoticeWords?, _ place: Place, banner: Banner?) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      if let words {
        PopoverRowWords(sign: words.sign.row, headline: words.text) {
          ForEach([words.issue, words.detail].compactMap(\.self), id: \.self) { Text($0) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
      } else if let banner {
        RefusalLine(banner: banner)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    // At the opening macOS gives the focus to the first control, so the words come before a button that writes.
    .focusable(words?.action?.takesReturn != true, interactions: .activate)
    .focused($focus, equals: place)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func button(_ action: NoticeWords.Action) -> some View {
    let takesReturn = leads && action.takesReturn
    return PopoverRowButton(
      title: action.title, label: action.label, keys: takesReturn ? [.space, .return] : [.space],
      isDisabled: isActing
    ) {
      pressed = action
      act(action)
    }
    .keyboardShortcut(takesReturn ? .defaultAction : nil)
  }
}

extension NoticeWords.Sign {
  fileprivate var row: PopoverRowSign {
    switch self {
    case .needsOwner: .error
    case .changed: PopoverRowSign(symbol: NoticeLook.Symbol.changed, needsOwner: false)
    case .undone: PopoverRowSign(symbol: NoticeLook.Symbol.undone, needsOwner: false)
    }
  }
}

private struct NoticeLines: View {
  let words: NoticeWords
  let banner: Banner?

  var body: some View {
    if !words.changes.isEmpty { ChangeList(changes: words.changes) }
    if let technical = words.technical {
      TechnicalDetails(text: technical)
        .font(.callout)
        .padding(.leading, Look.Session.textIndent)
    }
    if let advice = words.advice { line(advice) }
    if let caution = words.caution { line(caution) }
    if let banner { RefusalLine(banner: banner) }
    if let heldBack = words.heldBack { line(heldBack) }
  }

  private func line(_ text: String) -> some View {
    Text(text)
      .font(.callout)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.leading, Look.Session.textIndent)
  }
}

private struct RefusalLine: View {
  let banner: Banner

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Look.Session.gap) {
      PopoverRowSign.error
        .accessibilityLabel("Error")
      ExplanationView(explanation: banner.explanation)
        .font(.callout)
    }
  }
}

private struct ChangeList: View {
  let changes: [ChangeWords]

  var body: some View {
    ScrollView {
      Group {
        // A lazy stack guesses its height, so it stands only where any entries fill the largest height.
        if changes.count < NoticeLook.entriesThatFillTheList {
          VStack(spacing: 0) { entries }
        } else {
          LazyVStack(spacing: 0) { entries }
        }
      }
      .padding(.leading, Look.Session.textIndent)
    }
    .scrollBounceBehavior(.basedOnSize)
    .scrollIndicatorsFlash(onAppear: true)
    .frame(maxHeight: NoticeLook.listHeight)
    .fixedSize(horizontal: false, vertical: true)
  }

  private var entries: some View {
    ForEach(Array(changes.enumerated()), id: \.offset) { _, change in ChangeEntry(change: change) }
  }
}

private struct ChangeEntry: View {
  let change: ChangeWords

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: Look.Session.gap) {
        Text(change.name)
        Spacer(minLength: 0)
        values
      }
      .lineLimit(1)
      .frame(height: Look.Session.line)
      VStack(alignment: .leading, spacing: 0) {
        Text(change.name)
        values
          .multilineTextAlignment(.trailing)
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
      .fixedSize(horizontal: false, vertical: true)
      .padding(.vertical, NoticeLook.wrappedPadding)
    }
    .font(.callout)
    .monospacedDigit()
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(change.sentence)
  }

  private var values: Text {
    Text("\(Text("\(change.before) →").foregroundStyle(.secondary)) \(Text(change.after))")
  }
}

#if DEBUG
  import TrackerCore

  extension ChangeWords {
    fileprivate static func preview(_ number: Int) -> ChangeWords {
      ChangeWords(
        ConfigChange(
          path: "/clients/client-\(number)/rate", before: "\(90 + 10 * number)", after: "\(100 + 10 * number)"))
    }
  }

  extension NoticeWords {
    static let previewStartFailed = NoticeWords(
      sign: .needsOwner, text: "Configuration not loaded",
      technical: "The folder “tended” could not be made.",
      action: .tryStart)
    static let previewLookProblem = NoticeWords(
      sign: .needsOwner, text: "Configuration not read", action: .tryLook)
    static let previewConflict = NoticeWords(
      sign: .needsOwner, text: "Configuration conflict",
      issue: "Line 12: The rate is not an amount.",
      advice: "The file was edited before the app could write its change. "
        + "Copy your edit, remove the file, wait for the app to write it again, then edit the new file.",
      action: .showFile)
    static let previewInvalidFile = NoticeWords(
      sign: .needsOwner, text: "Configuration error", issue: "Line 12: The rate is not an amount.",
      caution: "Restoring loses the present text of the file.", action: .restore(.text(sha256: "")))
    static let previewWriteFailed = NoticeWords(
      sign: .needsOwner, text: "Configuration not written", action: .writeAgain)
    static let previewNotice = previewNotice(changes: 2)
    static let previewLongNotice = previewNotice(changes: 10)

    static let previewCaution = previewNotice(
      changes: 1,
      caution: "Undo also takes back the later edits of comments. Undo replaces the file with the starter file.")
    static let previewTakenBack = NoticeWords(
      sign: .undone, text: "Change undone", detail: "The file now holds the starter file.",
      changes: [.preview(1)])

    private static func previewNotice(changes: Int, caution: String? = nil) -> NoticeWords {
      NoticeWords(
        sign: .changed, text: "Configuration changed", detail: "From 15 Jan 2026",
        changes: (1...changes).map(ChangeWords.preview), caution: caution,
        action: .undo(version: 2, versionInForce: 2))
    }
  }

  private struct LinePreview: View {
    var words: NoticeWords?
    var takenBack: NoticeWords?
    let scheme: ColorScheme

    var body: some View {
      ConfigLineView(shown: ShownNotice(words: words, takenBack: takenBack), leads: true) { _ in }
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
