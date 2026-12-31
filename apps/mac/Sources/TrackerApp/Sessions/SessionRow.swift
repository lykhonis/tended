import SwiftUI

// Equatable, so that an event of another session does not draw it again.
struct SessionRow: View, Equatable {
  let item: SessionItem
  let linesWhenOpen: [SessionLine]?
  let isMarked: Bool
  let model: SessionsModel

  nonisolated static func == (one: SessionRow, other: SessionRow) -> Bool {
    one.item == other.item && one.linesWhenOpen == other.linesWhenOpen && one.isMarked == other.isMarked
      && one.model === other.model
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        model.toggle(item.id)
      } label: {
        SessionHeader(item: item, isOpen: linesWhenOpen != nil, isMarked: isMarked)
      }
      .buttonStyle(RowButtonStyle())
      .focusable(false)
      .help([item.title, item.path].compactMap(\.self).joined(separator: "\n"))
      .accessibilityValue(linesWhenOpen == nil ? "Closed" : "Open")
      if let linesWhenOpen { SessionLines(lines: linesWhenOpen).transition(.opacity) }
    }
  }
}

// The lines come over several frames, because all of them at once take longer than one.
private struct SessionLines: View {
  let lines: [SessionLine]
  @State private var shownCount = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let linesPerFrame = 2

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(reduceMotion ? lines[...] : lines.prefix(shownCount)) { SessionLineView(line: $0).transition(.opacity) }
    }
    .font(.callout)
    .monospacedDigit()
    .lineLimit(1)
    .padding(.leading, Look.Session.textIndent)
    .frame(height: CGFloat(lines.count) * Look.Session.line, alignment: .top)
    .clipped()
    .overlay(alignment: .leading) { Rail() }
    .padding(.vertical, Look.Session.linesPadding)
    .task {
      while shownCount < SessionList.maxLines, (try? await Task.sleep(for: Look.untilNextFrame)) != nil {
        shownCount += Self.linesPerFrame
      }
    }
  }
}

private struct Rail: View {
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    Capsule()
      .fill(.primary.opacity(RibbonShade(contrast: contrast).resting))
      .frame(width: Look.Session.rail)
      .padding(.leading, (Look.Session.textIndent - Look.Session.gap - Look.Session.rail) / 2)
      .padding(.vertical, Look.Session.linesPadding)
      .accessibilityHidden(true)
  }
}

private struct SessionHeader: View {
  let item: SessionItem
  let isOpen: Bool
  let isMarked: Bool
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    VStack(alignment: .leading, spacing: Look.Session.strokeGap) {
      HStack(alignment: .top, spacing: Look.Session.gap) {
        SessionSign(signal: item.signal)
          .padding(.top, Look.Session.signInset)
        VStack(alignment: .leading, spacing: Look.Session.textGap) {
          HStack(spacing: Look.Session.gap) {
            Text(item.title)
              .fontWeight(.medium)
              .foregroundStyle(item.isLive ? .primary : .secondary)
            Spacer(minLength: 0)
            WorkTimeView(work: item.work)
              .foregroundStyle(item.isLive ? .primary : .secondary)
          }
          HStack(spacing: Look.Session.gap) {
            Text(item.folder ?? "")
              .foregroundStyle(.secondary)
              .truncationMode(.middle)
            Spacer(minLength: 0)
            Text(item.state)
              .fontWeight(item.signal == .needsOwner ? .semibold : .regular)
              .foregroundStyle(item.signal == .needsOwner ? .primary : .secondary)
              .fixedSize()
              .contentTransition(.opacity)
          }
          .font(.callout)
        }
        .lineLimit(1)
      }
      SessionStroke(bars: item.bars, signal: item.signal)
    }
    .monospacedDigit()
    .overlay(alignment: .topTrailing) {
      Image(systemName: Look.Symbol.open)
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary)
        .rotationEffect(.degrees(isOpen ? 90 : 0))
        .opacity(isMarked || isOpen ? 1 : 0)
        .offset(x: Look.Session.chevronOffset, y: Look.Session.signInset)
        .accessibilityHidden(true)
    }
    .padding(.vertical, Look.Session.padding)
    .frame(width: Look.Session.width, height: Look.Session.closedRow)
    .contentShape(.rect)
    .background {
      RoundedRectangle(cornerRadius: Look.Session.cornerRadius)
        .fill(.primary.opacity(isMarked ? RibbonShade(contrast: contrast).mark : 0))
        .padding(.horizontal, -Look.Session.markOverhang)
    }
  }
}

private struct RowButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
  }
}

struct WorkTimeView: View {
  let work: WorkTime
  @Environment(\.isSeen) private var isSeen

  var body: some View {
    Group {
      switch work {
      case .counting(let start):
        TimelineView(EveryFullSecond(isSeen: isSeen)) { moment in
          Counter(words: LocalTime().counter(max(0, Int(moment.date.timeIntervalSince(start)))))
        }
      case .total(let words): Text(words).accessibilityLabel("Agents worked \(words)")
      }
    }
    .fixedSize()
  }
}

// A width that changes would lay out the whole popover each second.
private struct Counter: View {
  let words: String

  var body: some View {
    Text(String(words.map { $0.isNumber ? "0" : $0 }))
      .hidden()
      .overlay { Text(words).fixedSize() }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Agents worked \(words)")
  }
}

private struct SessionLineView: View {
  let line: SessionLine

  var body: some View {
    HStack(spacing: Look.Session.gap) {
      switch line {
      case .subagent(let subagent):
        Text(subagent.title)
          .foregroundStyle(subagent.signal == .done ? .secondary : .primary)
          .accessibilityLabel("\(subagent.title), \(subagent.state)")
        Spacer(minLength: 0)
        StillSign(signal: subagent.signal, height: Look.Session.smallSign)
        WorkTimeView(work: subagent.work)
          .foregroundStyle(.secondary)
      case .event(let event):
        Text(event.words)
        if let subject = event.subject {
          Text(subject).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        Text(event.time).foregroundStyle(.secondary).fixedSize()
      }
    }
    .frame(width: Look.Session.width - Look.Session.textIndent, height: Look.Session.line)
    .accessibilityElement(children: .combine)
  }
}
