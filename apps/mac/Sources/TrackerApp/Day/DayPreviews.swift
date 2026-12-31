#if DEBUG
  import SwiftUI

  private struct DayViewPreview: View {
    @State private var model: DayModel
    private let prepare: @MainActor (DayModel) async -> Void

    init(hasClients: Bool = true, _ prepare: @escaping @MainActor (DayModel) async -> Void = { _ in }) {
      _model = State(initialValue: DaySample.model(hasClients: hasClients))
      self.prepare = prepare
    }

    var body: some View {
      DayView(model: model)
        .frame(width: WindowLook.width, height: WindowLook.height)
        .task {
          while model.content == nil { try? await Task.sleep(for: Look.untilNextFrame) }
          await prepare(model)
        }
    }

    static func select(_ model: DayModel) async {
      model.select(DaySample.half, on: DayRow(owner: .place(.folder("/play/notes"))))
    }

    static func ask(_ model: DayModel) async {
      guard let target = model.content?.targets.last else { return }
      await model.assign(.session("ses-tools"), to: target)
    }
  }

  private struct RuleOfferPreview: View {
    @State private var offer = RuleOfferModel(
      calculation: DaySample(), snapshots: PreviewRecords(), config: PreviewConfig(), now: { DaySample.now })

    var body: some View {
      VStack {
        if let rule = offer.rule { RuleOfferView(offer: offer, rule: rule, save: {}, decline: {}) }
      }
      .padding(Look.Popover.padding)
      .frame(width: DayLook.popover)
      .task {
        guard let day = try? DaySample.loaded(), let target = day.content.targets.last else { return }
        offer.offer(for: day.sessions["ses-tools"], to: target, in: day.input)
      }
    }
  }

  #Preview("Day, dark") { DayViewPreview(DayViewPreview.select).preferredColorScheme(.dark) }
  #Preview("Day, light") { DayViewPreview(DayViewPreview.select).preferredColorScheme(.light) }
  #Preview("Day, without clients, dark") { DayViewPreview(hasClients: false).preferredColorScheme(.dark) }
  #Preview("Day, without clients, light") { DayViewPreview(hasClients: false).preferredColorScheme(.light) }
  #Preview("Day, an effect, dark") { DayViewPreview(DayViewPreview.ask).preferredColorScheme(.dark) }
  #Preview("Day, an effect, light") { DayViewPreview(DayViewPreview.ask).preferredColorScheme(.light) }
  #Preview("Folder rule, dark") { RuleOfferPreview().preferredColorScheme(.dark) }
  #Preview("Folder rule, light") { RuleOfferPreview().preferredColorScheme(.light) }
  #Preview("Day, loading, dark") {
    DayPlaceholder().frame(width: WindowLook.width).preferredColorScheme(.dark)
  }
  #Preview("Day, loading, light") {
    DayPlaceholder().frame(width: WindowLook.width).preferredColorScheme(.light)
  }
#endif
