import SwiftUI

struct WindowContent: View {
  let app: RunningApp
  @State private var day: DayModel?

  var body: some View {
    Group {
      if let day { DayView(model: day) } else { DayPlaceholder() }
    }
    // The window keeps its state while it is closed, so the day and an undo are there when it opens again.
    .onAppear { if day == nil { day = DayModel(app) } }
  }
}
