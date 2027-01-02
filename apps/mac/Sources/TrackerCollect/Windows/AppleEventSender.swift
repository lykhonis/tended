import Foundation

package struct AppleEventSender: Sendable {
  package typealias Deliver =
    @Sendable (_ event: ChromeEvent, _ processID: Int32, _ limit: Duration) -> Result<
      AppleEventAnswer, AppleEventFailure
    >

  private let requests: ProcessRequests
  private let deliver: Deliver

  package init(mayRead: @escaping @Sendable (_ processID: Int32) -> Bool) {
    self.init(requests: ProcessRequests(mayRead: mayRead), deliver: Self.deliverBySystem)
  }

  package init(requests: ProcessRequests, deliver: @escaping Deliver) {
    self.requests = requests
    self.deliver = deliver
  }

  package func end(in limit: Duration) -> ContinuousClock.Instant { requests.end(in: limit) }

  package func send(
    _ event: ChromeEvent, to processID: Int32, until end: ContinuousClock.Instant
  ) async -> Result<AppleEventAnswer, AppleEventFailure> {
    let deliver = deliver
    switch await requests.answer(of: processID, until: end, by: { deliver(event, processID, $0) }) {
    case .success(let answer): return answer
    case .failure(.notAllowed): return .failure(.notAllowed)
    case .failure(.late): return .failure(.late)
    }
  }

  static func deliverBySystem(
    _ event: ChromeEvent, to processID: Int32, within limit: Duration
  ) -> Result<AppleEventAnswer, AppleEventFailure> {
    guard let made = event.descriptor(to: processID) else { return .failure(.notMade) }
    do {
      return AppleEventAnswer.read(
        try made.sendEvent(options: [.waitForReply, .neverInteract], timeout: limit / .seconds(1)))
    } catch {
      return .failure(AppleEventFailure(code: (error as NSError).code))
    }
  }
}
