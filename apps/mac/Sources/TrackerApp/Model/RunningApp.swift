@MainActor
struct RunningApp {
  let services: AppServices
  let notice = NoticeMark()
  let configStart: ConfigStart

  init(services: AppServices, now: @escaping @Sendable () -> Int64) {
    self.services = services
    configStart = ConfigStart(service: services.config)
  }
}
