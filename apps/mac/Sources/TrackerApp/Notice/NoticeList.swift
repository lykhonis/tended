import SwiftUI

struct NoticeList<Item, Entry: View>: View {
  let items: [Item]
  @ViewBuilder let entry: (Item) -> Entry

  var body: some View {
    ScrollView {
      Group {
        // A lazy stack guesses its height, so it stands only where any entries fill the largest height.
        if items.count < NoticeLook.entriesThatFillTheList {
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
    ForEach(Array(items.enumerated()), id: \.offset) { _, item in entry(item) }
  }
}
