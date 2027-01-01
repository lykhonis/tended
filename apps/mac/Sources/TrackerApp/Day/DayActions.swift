import SwiftUI
import TrackerCore

struct AssignMenu: View {
  static let ofSession = "Assign session"

  let title: String
  let scope: Actions.Scope?
  let model: DayModel

  var body: some View {
    Menu(title) {
      ForEach(model.content?.targets ?? [], id: \.self) { target in
        Button(target.name) {
          if let scope { Task.immediate { await model.assign(scope, to: target) } }
        }
      }
    }
    .disabled(scope == nil)
  }
}

struct SelectionActions: View {
  let model: DayModel
  let row: DayRow

  var body: some View {
    if model.canAssign { AssignMenu(title: title, scope: scope, model: model) }
    if row.sessionID == nil {
      Button("Exclude my time") { Task.immediate { await model.exclude() } }
        .disabled(!model.canExclude)
    }
  }

  private var range: TimeRange? { model.selection?.range(on: row) }

  private var scope: Actions.Scope? {
    range != nil ? model.selection?.scope : row.sessionID.map { .session($0) }
  }

  private var title: String {
    if let range { return "Assign \(model.time.span(range))" }
    return row.sessionID == nil ? "Assign" : AssignMenu.ofSession
  }
}

struct TargetChooser: View {
  let model: DayModel
  @FocusState private var isFocused: Bool
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    let targets = model.content?.targets ?? []
    ScrollViewReader { scroll in
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(targets, id: \.self) { target in
            Button {
              Task.immediate { await model.assignSelection(to: target) }
              model.stopChoosing()
            } label: {
              Text(target.name)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DayLook.choicePadding)
                .background(
                  .primary.opacity(target == model.choice ? RibbonShade(contrast: contrast).resting : 0),
                  in: .rect(cornerRadius: DayLook.cornerRadius)
                )
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .accessibilityAddTraits(target == model.choice ? .isSelected : [])
          }
        }
        .padding(DayLook.choicePadding)
      }
      .scrollBounceBehavior(.basedOnSize)
      .onChange(of: model.choice) { if let choice = model.choice { scroll.scrollTo(choice) } }
    }
    .frame(width: DayLook.choices)
    .frame(maxHeight: DayLook.largestChoices)
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityLabel("Assign to")
    .focusable(interactions: [.activate, .edit])
    .focused($isFocused)
    .focusEffectDisabled()
    .onDayKeys(model)
    .onAppear { isFocused = true }
  }
}

struct DayBar: View {
  let model: DayModel

  var body: some View {
    HStack(spacing: DayLook.barGap) {
      Text(words).lineLimit(1)
      Spacer(minLength: 0)
      ForEach(model.undosNewestFirst) { undo in
        let title = undo.title(model.time)
        Button(title) { Task.immediate { await model.undo(undo) } }
          .keyboardShortcut(undo == model.undosNewestFirst.first ? KeyboardShortcut("z") : nil)
          .disabled(!model.canUndo)
          .lineLimit(1)
          .truncationMode(.middle)
          .help(title)
      }
      Button("Exclude my time") { Task.immediate { await model.exclude() } }
        .disabled(!model.canExclude)
      if model.canAssign {
        AssignMenu(title: "Assign", scope: model.canAssignSelection ? model.selection?.scope : nil, model: model)
          .fixedSize()
      }
    }
    .monospacedDigit()
    .frame(height: DayLook.bar)
  }

  private var words: String {
    guard let selection = model.selection else { return "" }
    return [selection.row.sessionID.map(model.title), selection.range.map(model.time.span)].compactMap(\.self)
      .joined(separator: ", ")
  }
}
