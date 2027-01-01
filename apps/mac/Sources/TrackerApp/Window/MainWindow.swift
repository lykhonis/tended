import SwiftUI

struct MainWindow: View {
  static let id = "main"
  static let title = "Timeline"

  let model: AppModel

  var body: some View {
    Group {
      switch (model.running, model.phase) {
      case (let running?, _): WindowContent(app: running)
      case (nil, .failed(let summary)):
        BannerView(banner: Banner(explanation: summary.detail ?? Explanation(text: summary.title), isError: true))
          .padding(DayLook.padding)
      case (nil, .starting), (nil, .running): DayPlaceholder()
      }
    }
    .frame(
      minWidth: WindowLook.smallestWidth, maxWidth: .infinity, minHeight: WindowLook.smallestHeight,
      maxHeight: .infinity, alignment: .top)
  }

  static func bringForward() async { await NSWindow.bringForward(NSUserInterfaceItemIdentifier(id)) }
}
