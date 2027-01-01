import SwiftUI
import TrackerCore
import TrackerReport

struct DayView: View {
  let model: DayModel
  var isMouseDown: () -> Bool = { NSEvent.pressedMouseButtons != 0 }

  var body: some View {
    VStack(spacing: 0) {
      DayHeader(model: model).padding(DayLook.padding)
      Divider()
      DayTimeline(model: model, isMouseDown: isMouseDown)
        .overlay(alignment: .bottom) { failures }
      Divider()
      DayBar(model: model)
        .padding(.horizontal, DayLook.padding)
        .padding(.vertical, DayLook.barGap)
    }
    .whileSeen(opened: model.appeared, closed: model.disappeared, everyHalfMinute: model.renewToday)
  }

  @ViewBuilder private var failures: some View {
    if model.failure != nil || model.changeFailure != nil {
      VStack(spacing: DayLook.barGap) {
        if let failure = model.failure {
          HStack(alignment: .firstTextBaseline) {
            BannerView(banner: Banner(explanation: failure, isError: true))
            Button("Try again", action: model.tryAgain)
          }
        }
        if let failure = model.changeFailure {
          BannerView(
            banner: Banner(explanation: failure, isError: true, canDismiss: true), dismiss: model.dismissFailure)
        }
      }
      .padding(DayLook.bannerPadding)
      .background(.regularMaterial, in: .rect(cornerRadius: DayLook.cornerRadius))
      .padding(DayLook.padding)
    }
  }
}

private struct DayHeader: View {
  let model: DayModel

  var body: some View {
    HStack(spacing: DayLook.barGap) {
      Text(DayText.words(model.day, locale: model.time.locale) ?? model.day)
        .font(DayLook.title)
        .monospacedDigit()
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      CalendarDayPicker(title: "Day", day: model.day, latest: model.today, choose: model.show)
        .labelsHidden()
      Button("Previous day", systemImage: DayLook.Symbol.before) { move(-1) }
        .labelStyle(.iconOnly)
        .keyboardShortcut("[")
      Button("Today") { model.show(model.today) }
        .disabled(model.isToday)
      Button("Next day", systemImage: DayLook.Symbol.after) { move(1) }
        .labelStyle(.iconOnly)
        .keyboardShortcut("]")
        .disabled(model.isToday)
    }
  }

  private func move(_ days: Int) { model.show(CalendarDay.day(model.day, plus: days)) }
}

private struct DayTimeline: View {
  let model: DayModel
  let isMouseDown: () -> Bool
  @FocusState private var isFocused: Bool

  var body: some View {
    ScrollViewReader { scroll in
      ScrollView {
        if let content = model.content {
          lanes(of: content)
        } else {
          DayPlaceholder()
        }
      }
      .focusable(interactions: [.activate, .edit])
      .focused($isFocused)
      .focusEffectDisabled()
      .onDayKeys(model)
      // A press of the mouse gives the timeline the focus too, and that selects nothing.
      .onChange(of: isFocused) { if isFocused, model.selection == nil, !isMouseDown() { _ = model.press(.down) } }
      .onChange(of: model.selection?.row) {
        guard let row = model.selection?.row else { return }
        isFocused = true
        scroll.scrollTo(row)
      }
      .onChange(of: model.shownPlace) {
        if let place = model.shownPlace { scroll.scrollTo(PopoverAnchor(target: place)) }
      }
    }
  }

  private func lanes(of content: DayContent) -> some View {
    let scale = DayScale(range: content.range)
    return LazyVStack(alignment: .leading, spacing: DayLook.groupGap, pinnedViews: .sectionHeaders) {
      Section {
        // Made at once, because a lane that is not made yet can neither be scrolled to nor show a popover.
        VStack(alignment: .leading, spacing: DayLook.groupGap) {
          ForEach(content.clients) { LaneGroupView(group: $0, scale: scale, model: model) }
          if content.hasClients, !content.places.isEmpty {
            Text(PlaceWords.noClient)
              .font(.title3)
              .foregroundStyle(.secondary)
              .accessibilityAddTraits(.isHeader)
          }
          ForEach(content.places) { LaneGroupView(group: $0, scale: scale, model: model) }
          if content.rows.isEmpty { Text("No recorded time").foregroundStyle(.secondary) }
        }
      } header: {
        HoursView(hours: scale.hours(model.time))
      }
    }
    .padding([.horizontal, .bottom], DayLook.padding)
  }
}

private struct HoursView: View {
  let hours: [DayScale.Hour]

  var body: some View {
    GeometryReader { place in
      ForEach(hours, id: \.fraction) { hour in
        Text(hour.label)
          .fixedSize()
          .frame(height: place.size.height)
          .offset(x: hour.fraction * place.size.width)
      }
    }
    .font(.caption)
    .monospacedDigit()
    .foregroundStyle(.secondary)
    .frame(height: DayLook.axis)
    .padding(.leading, DayLook.labels + DayLook.columnGap)
    .padding(.trailing, DayLook.lengths + DayLook.columnGap)
    .background(.background)
    .accessibilityHidden(true)
  }
}

struct DayPlaceholder: View {
  private static let groups = 4

  var body: some View {
    VStack(alignment: .leading, spacing: DayLook.groupGap) {
      ForEach(0..<Self.groups, id: \.self) { _ in
        VStack(alignment: .leading, spacing: DayLook.rowGap) {
          Text("The name of a client").fontWeight(.medium)
          VStack(spacing: 0) {
            ForEach([PlaceWords.you, PlaceWords.agents], id: \.self) { who in
              HStack(spacing: DayLook.columnGap) {
                Text(who).font(.callout).frame(width: DayLook.labels, alignment: .leading)
                RoundedRectangle(cornerRadius: DayLook.blockRadius).fill(.quaternary).frame(height: DayLook.block)
              }
              .frame(height: DayLook.lane)
            }
          }
          .padding(.vertical, DayLook.rowPadding)
          .padding(.trailing, DayLook.lengths + DayLook.columnGap)
        }
      }
    }
    .redacted(reason: .placeholder)
    .padding(.top, DayLook.axis + DayLook.groupGap)
    .padding(.horizontal, DayLook.padding)
    .accessibilityElement()
    .accessibilityLabel("Loading")
  }
}
