@MainActor
struct RunningApp {
  let services: AppServices
  let now: @Sendable () -> Int64
  let notice = NoticeMark()
  let importEnds = ImportEnds()
  let configStart: ConfigStart

  init(services: AppServices, now: @escaping @Sendable () -> Int64) {
    self.services = services
    self.now = now
    configStart = ConfigStart(service: services.config)
  }
}
