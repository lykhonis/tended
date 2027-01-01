import SwiftUI

struct CaptureReviewView: View {
  private enum Place { case words, action }

  let model: CaptureReviewModel
  let shown: CaptureReview?
  @FocusState private var focus: Place?
  @State private var stoodForAWhile: CaptureReview?
  @State private var wasConfirmed = false
  @Environment(\.isSeen) private var isSeen
  @Environment(\.stillAfterAMove) private var still

  var body: some View {
    PopoverRowPlace(item: shown, isSettled: isSeen) { drawn in
      VStack(alignment: .leading, spacing: NoticeLook.spacing) {
        HStack(alignment: .firstTextBaseline, spacing: Look.Row.buttonGap) {
          headline(drawn)
          button(drawn)
            .padding(.vertical, -NoticeLook.buttonOverhang)
            .focused($focus, equals: .action)
        }
        if drawn.isOpen { NoticeList(items: drawn.lines, entry: CaptureReviewEntry.init).modifier(FadeWhereItGoesOn()) }
        if let banner = drawn.banner { FailedReview(explanation: banner.explanation) }
      }
      .padding(.vertical, Look.Session.padding)
      .frame(width: Look.Session.width, alignment: .leading)
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Recording")
    }
    .task(id: shown) {
      stoodForAWhile = nil
      if (try? await Task.sleep(for: still)) != nil { stoodForAWhile = shown }
    }
    .onChange(of: isSeen) { if !isSeen { focus = nil } }
    // macOS would give the focus of the button that is gone to the next one, and a second press would act there.
    .onChange(of: shown == nil) { _, isGone in
      if isGone, focus == .action || wasConfirmed { focus = nil }
      wasConfirmed = false
    }
  }

  private func headline(_ drawn: CaptureReview) -> some View {
    PopoverRowWords(sign: .error, headline: "Recording changed") {
      if let count = drawn.count { Text(count) }
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
    // At the opening macOS gives the focus to the first control, so the words come before the button.
    .focusable(interactions: .activate)
    .focused($focus, equals: .words)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func button(_ drawn: CaptureReview) -> some View {
    PopoverRowButton(title: drawn.isOpen ? "OK" : "Review", keys: [.space], isDisabled: model.isActing) {
      if drawn.isOpen { confirm(drawn) } else { model.open() }
    }
  }

  private func confirm(_ drawn: CaptureReview) {
    guard drawn == stoodForAWhile else { return }
    wasConfirmed = true
    Task { await model.confirm(drawn) }
  }
}

private struct FadeWhereItGoesOn: ViewModifier {
  @State private var goesOn = false

  func body(content: Content) -> some View {
    content
      .onScrollGeometryChange(for: Bool.self) {
        $0.visibleRect.maxY < $0.contentSize.height - 1
      } action: {
        goesOn = $1
      }
      .mask {
        VStack(spacing: 0) {
          Color.black
          SessionLook.fade(from: .bottom, to: .top, isOn: goesOn)
            .frame(height: Look.Session.fade)
        }
      }
  }
}

private struct CaptureReviewEntry: View {
  let line: CaptureReview.Line

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(line.words)
      Text(line.time)
        .foregroundStyle(.secondary)
    }
    .font(.callout)
    .monospacedDigit()
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Look.Session.linesPadding)
    .accessibilityElement(children: .combine)
  }
}

private struct FailedReview: View {
  let explanation: Explanation

  var body: some View {
    PopoverRowWords(sign: .error, headline: explanation.text) {
      if let technical = explanation.technical { TechnicalDetails(text: technical) }
    }
    .font(.callout)
    .fixedSize(horizontal: false, vertical: true)
  }
}

#if DEBUG
  private struct ReviewPreview: View {
    let isOpen: Bool
    var banner: Banner?
    let scheme: ColorScheme

    var body: some View {
      CaptureReviewView(
        model: CaptureReviewModel(config: ReportedConfig(service: PreviewConfig()), time: LocalTime()),
        shown: CaptureReview(
          lines: [
            CaptureReview.Line(words: "Windows: switched on", time: "15 Jan 2026 at 09:30"),
            CaptureReview.Line(words: "bank.example: no longer excluded", time: "16 Jan 2026 at 14:05"),
          ], lastVersion: 2, isOpen: isOpen, banner: banner)
      )
      .padding(Look.Popover.padding)
      .frame(width: Look.Popover.width)
      .preferredColorScheme(scheme)
    }
  }

  #Preview("Recording changed, dark") { ReviewPreview(isOpen: false, scheme: .dark) }
  #Preview("Recording changed, light") { ReviewPreview(isOpen: false, scheme: .light) }
  #Preview("Review open, dark") { ReviewPreview(isOpen: true, scheme: .dark) }
  #Preview("Review open, light") { ReviewPreview(isOpen: true, scheme: .light) }
  #Preview("Review not stored") {
    ReviewPreview(
      isOpen: true, banner: Banner(explanation: Explanation(text: "Something went wrong."), isError: true),
      scheme: .dark)
  }
#endif
