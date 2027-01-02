import TrackerCore

public struct ChromeTabReader: TabReading {
  package static let bundleIdentifier = "com.google.Chrome"
  static let limit = Duration.milliseconds(500)
  private static let normalMode = "normal"

  public let browser = Self.bundleIdentifier
  private let sender: AppleEventSender
  private let onLate: @Sendable () -> Void

  public init(mayRead: @escaping @Sendable (_ processID: Int32) -> Bool = { _ in true }) {
    self.init(mayRead: mayRead, onLate: {})
  }

  package init(
    mayRead: @escaping @Sendable (_ processID: Int32) -> Bool, onLate: @escaping @Sendable () -> Void
  ) {
    self.init(sender: AppleEventSender(mayRead: mayRead), onLate: onLate)
  }

  init(sender: AppleEventSender, onLate: @escaping @Sendable () -> Void = {}) {
    self.sender = sender
    self.onLate = onLate
  }

  public func activeTab(processID: Int32) async -> TabAnswer {
    do throws(UnreadableTab) {
      return try await Reading(sender: sender, processID: processID, end: sender.end(in: Self.limit)).tab()
    } catch {
      if error.isLate { onLate() }
      return .unreadable(error.failure)
    }
  }

  private struct Reading {
    let sender: AppleEventSender
    let processID: Int32
    let end: ContinuousClock.Instant

    func tab() async throws(UnreadableTab) -> TabAnswer {
      let window = try await text(.id, of: .frontWindow)
      guard try await text(.mode, of: .window(id: window)) == normalMode else { return .privateWindow }
      let tab = ChromeObject.tab(id: try await text(.id, of: .activeTab(window: window)), window: window)
      let address = try await text(.address, of: tab)
      guard case .flag(let isLoading) = try await answer(.isLoading, of: tab) else { throw UnreadableTab(.failed) }
      let title = try await answer(.title, of: tab)
      guard try await text(.address, of: tab) == address else { return .unreadable(.changed) }
      if case .text(let title) = title, !isLoading { return .tab(address: address, title: title) }
      return .tab(address: address, title: nil)
    }

    private func text(_ property: ChromeObject.Property, of object: ChromeObject) async throws(UnreadableTab) -> String
    {
      guard case .text(let text) = try await answer(property, of: object) else { throw UnreadableTab(.failed) }
      return text
    }

    private func answer(
      _ property: ChromeObject.Property, of object: ChromeObject
    ) async throws(UnreadableTab) -> AppleEventAnswer {
      switch await sender.send(.get(property, of: object), to: processID, until: end) {
      case .success(let answer): return answer
      case .failure(.notPermitted): throw UnreadableTab(.noPermission)
      case .failure(.noObject): throw UnreadableTab(.noWindow)
      case .failure(.late): throw .late
      case .failure(.notAllowed), .failure(.notMade), .failure(.reported): throw UnreadableTab(.failed)
      }
    }
  }
}
