import SwiftUI
import TrackerCore

struct LaneGroupView: View {
  let group: LaneGroup
  let scale: DayScale
  let model: DayModel

  var body: some View {
    VStack(alignment: .leading, spacing: DayLook.rowGap) {
      HStack(spacing: DayLook.headingGap) {
        Text(group.name)
          .fontWeight(.medium)
          .lineLimit(1)
          .accessibilityAddTraits(.isHeader)
          .modifier(TargetPopover(target: group.target, model: model))
        if group.isShared { Text(PlaceWords.shared).font(.callout).foregroundStyle(.secondary) }
        ForEach(group.projects, id: \.self) { ProjectChip(target: $0, model: model) }
      }
      RowView(row: DayRow(owner: group.owner), model: model) {
        VStack(alignment: .leading, spacing: 0) {
          LaneLabel(text: PlaceWords.you)
          if group.agents != nil { LaneLabel(text: PlaceWords.agents) }
        }
      } lanes: {
        LanePair(
          row: DayRow(owner: group.owner), own: group.own, agents: group.agents, height: DayLook.lane,
          block: DayLook.block, scale: scale, model: model)
      } lengths: {
        LengthsView(time: group.time, hasAgents: group.agents != nil, height: DayLook.lane)
      }
      ForEach(group.sessions) { session in
        SessionLaneView(session: session, row: row(of: session), scale: scale, model: model)
      }
    }
    .modifier(TargetPlace(target: group.target, model: model))
  }

  private func row(of session: SessionLane) -> DayRow { DayRow(owner: group.owner, sessionID: session.id) }
}

private struct SessionLaneView: View {
  let session: SessionLane
  let row: DayRow
  let scale: DayScale
  let model: DayModel

  var body: some View {
    RowView(row: row, model: model) {
      if model.canAssign {
        title
          .draggable(session.id) { Text(session.title).padding(DayLook.chipPadding) }
          .contextMenu { AssignMenu(title: AssignMenu.ofSession, scope: .session(session.id), model: model) }
      } else {
        title
      }
    } lanes: {
      LanePair(
        row: row, own: session.own, agents: session.agents, height: DayLook.sessionLane, block: DayLook.sessionBlock,
        scale: scale, model: model)
    } lengths: {
      LengthsView(time: session.time, hasAgents: true, height: DayLook.sessionLane)
    }
  }

  private var title: some View {
    Text(session.title)
      .font(.callout)
      .lineLimit(1)
      .frame(maxWidth: .infinity, alignment: .leading)
      .frame(height: 2 * DayLook.sessionLane)
      .contentShape(.rect)
      .onTapGesture { model.select(nil, on: row) }
      .help(session.title)
  }
}

private struct RowView<Label: View, Lanes: View, Lengths: View>: View {
  let row: DayRow
  let model: DayModel
  @ViewBuilder let label: Label
  @ViewBuilder let lanes: Lanes
  @ViewBuilder let lengths: Lengths
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    HStack(spacing: DayLook.columnGap) {
      label.frame(width: DayLook.labels, alignment: .leading)
      lanes
      lengths.frame(width: DayLook.lengths, alignment: .trailing)
    }
    .padding(.vertical, DayLook.rowPadding)
    .background {
      RoundedRectangle(cornerRadius: DayLook.cornerRadius)
        .fill(.primary.opacity(isSelected ? RibbonShade(contrast: contrast).mark : 0))
        .padding(.horizontal, -DayLook.headingGap)
    }
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .popover(isPresented: choosing, arrowEdge: .bottom) { TargetChooser(model: model) }
    .id(row)
  }

  private var isSelected: Bool { model.selection?.row == row }

  private var choosing: Binding<Bool> {
    Binding(
      get: { isSelected && model.choice != nil },
      set: { if !$0, isSelected { model.stopChoosing() } })
  }
}

private struct LaneLabel: View {
  let text: String

  var body: some View {
    Text(text)
      .font(.callout)
      .foregroundStyle(.secondary)
      .frame(height: DayLook.lane)
      .accessibilityHidden(true)
  }
}

private struct LengthsView: View {
  let time: UnassignedTime?
  let hasAgents: Bool
  let height: CGFloat

  var body: some View {
    VStack(alignment: .trailing, spacing: 0) {
      if let time {
        length(time.attentionSeconds, of: PlaceWords.you)
        if hasAgents { length(time.agentSeconds, of: PlaceWords.agents) }
      }
    }
    .font(height < DayLook.lane ? .caption : .callout)
    .foregroundStyle(.secondary)
    .monospacedDigit()
  }

  private func length(_ seconds: Int, of who: String) -> some View {
    let words = PlaceWords.length(seconds: seconds)
    return Text(words)
      .frame(height: height)
      .accessibilityLabel("\(who), \(words)")
  }
}

private struct ProjectChip: View {
  let target: AssignTarget
  let model: DayModel

  var body: some View {
    Text(target.project ?? target.client)
      .font(.callout)
      .lineLimit(1)
      .foregroundStyle(.secondary)
      .padding(DayLook.chipPadding)
      .overlay { Capsule().strokeBorder(.separator) }
      .modifier(TargetPlace(target: target, model: model))
      .modifier(TargetPopover(target: target, model: model))
  }
}

private struct TargetPlace: ViewModifier {
  let target: AssignTarget?
  let model: DayModel
  @State private var isDroppedOn = false

  func body(content: Content) -> some View {
    if let target {
      content
        .contentShape(.rect)
        .dropDestination(for: String.self) { ids, _ in
          model.drop(ids, on: target)
        } isTargeted: {
          isDroppedOn = $0
        }
        .overlay {
          RoundedRectangle(cornerRadius: DayLook.cornerRadius)
            .strokeBorder(Palette.fern, lineWidth: DayLook.ring)
            .padding(-DayLook.rowPadding)
            .opacity(isDroppedOn ? 1 : 0)
            .allowsHitTesting(false)
        }
    } else {
      content
    }
  }
}

struct PopoverAnchor: Hashable {
  let target: AssignTarget
}

private struct TargetPopover: ViewModifier {
  let target: AssignTarget?
  let model: DayModel

  func body(content: Content) -> some View {
    if let target {
      content
        .popover(isPresented: shown(target), arrowEdge: .bottom) { AssignmentView(model: model) }
        // Scrolling to a target that reaches up past the pinned hours keeps them from covering the name.
        .background { Color.clear.id(PopoverAnchor(target: target)).padding(.top, -DayLook.axis) }
    } else {
      content
    }
  }

  private func shown(_ target: AssignTarget) -> Binding<Bool> {
    Binding(get: { model.shownPlace == target }, set: { if !$0 { model.putAside(target) } })
  }
}
