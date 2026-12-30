import Observation
import TrackerConfig

@MainActor @Observable
final class ConfigStart {
  private(set) var failure: Explanation?
  private var isStarting = false
  private let service: any ConfigServing
  private let report: @Sendable (any Error) -> Void

  init(
    service: any ConfigServing, report: @escaping @Sendable (any Error) -> Void = ConfigFailureLog.report
  ) {
    self.service = service
    self.report = report
  }

  func start() async {
    guard !isStarting else { return }
    isStarting = true
    defer { isStarting = false }
    do {
      try await service.start()
      failure = nil
    } catch {
      guard !Task.isCancelled else { return }
      report(error)
      failure = .of(error, otherwise: "The configuration could not be loaded.")
    }
  }
}
