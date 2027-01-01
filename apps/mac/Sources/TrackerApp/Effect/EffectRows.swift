import SwiftUI

struct EffectRows: View {
  let rows: [EffectRow]

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(rows) { EffectRowView(row: $0) }
      }
    }
    .scrollBounceBehavior(.basedOnSize)
    .scrollIndicatorsFlash(onAppear: true)
    .frame(height: min(CGFloat(rows.count) * EffectLook.row, EffectLook.largestList))
  }
}

private struct EffectRowView: View {
  let row: EffectRow

  var body: some View {
    VStack(alignment: .leading, spacing: EffectLook.lineGap) {
      HStack {
        Text(row.name)
        Spacer(minLength: 0)
        Text(row.day)
          .font(.callout)
          .foregroundStyle(.secondary)
          .fixedSize()
      }
      HStack {
        if row.hoursChange {
          EffectFigures(figures: row.hours)
        } else {
          Text("Hours unchanged")
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        if row.isInSavedReport {
          Image(systemName: EffectLook.Symbol.inSavedReport)
            .font(.callout)
            .foregroundStyle(.secondary)
            .help("In a saved report")
            .accessibilityLabel("In a saved report")
        }
      }
    }
    .lineLimit(1)
    .monospacedDigit()
    .frame(height: EffectLook.row, alignment: .top)
    .accessibilityElement(children: .combine)
  }
}

struct EffectFigures: View {
  let figures: [EffectFigure]

  var body: some View {
    HStack(spacing: EffectLook.figureGap) {
      ForEach(figures, id: \.who) { figure in
        Text(figure.text)
          .accessibilityLabel(figure.spoken)
      }
    }
    .font(.callout)
    .foregroundStyle(.secondary)
    .lineLimit(1)
    .minimumScaleFactor(EffectLook.smallestFigure)
    .monospacedDigit()
    .fixedSize(horizontal: false, vertical: true)
  }
}
