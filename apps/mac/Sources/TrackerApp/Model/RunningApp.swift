@MainActor
struct RunningApp {
  let services: AppServices
  let now: @Sendable () -> Int64
  let notice = NoticeMark()
  let importEnds = ImportEnds()
  let configStart: ConfigStart
  let today: TodayModel
  let actions: Actions

  init(services: AppServices, now: @escaping @Sendable () -> Int64) {
    self.services = services
    self.now = now
    configStart = ConfigStart(service: services.config)
    today = TodayModel(calculation: services.calculation, now: now)
    actions = Actions(corrections: services.corrections, observations: services.store, now: now)
  }
}
