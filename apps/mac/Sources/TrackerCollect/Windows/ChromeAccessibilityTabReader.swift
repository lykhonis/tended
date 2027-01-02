import ApplicationServices
import TrackerCore

struct AccessibleWindow: Sendable {
  enum Attribute: String, Sendable, CaseIterable {
    case title = "AXTitle"
    case document = "AXDocument"
  }

  let text: @Sendable (Attribute) -> Result<String?, WindowReadFailure>
}

public struct ChromeAccessibilityTabReader: TabReading {
  typealias FocusedWindow = @Sendable (_ processID: Int32) -> Result<AccessibleWindow?, WindowReadFailure>

  private static let normalEnding = " - Google Chrome"
  private static let privateEnding = " - Google Chrome (Incognito)"

  public let browser = ChromeTabReader.bundleIdentifier
  private let requests: ProcessRequests
  private let onLate: @Sendable () -> Void
  private let focusedWindow: FocusedWindow

  public init(mayRead: @escaping @Sendable (_ processID: Int32) -> Bool = { _ in true }) {
    self.init(mayRead: mayRead, onLate: {})
  }

  package init(
    mayRead: @escaping @Sendable (_ processID: Int32) -> Bool, onLate: @escaping @Sendable () -> Void
  ) {
    self.init(
      requests: ProcessRequests(mayRead: mayRead), onLate: onLate, focusedWindow: Self.focusedWindowOfSystem)
  }

  init(
    requests: ProcessRequests, onLate: @escaping @Sendable () -> Void = {}, focusedWindow: @escaping FocusedWindow
  ) {
    self.requests = requests
    self.onLate = onLate
    self.focusedWindow = focusedWindow
  }

  public func activeTab(processID: Int32) async -> TabAnswer {
    do throws(UnreadableTab) {
      return try await tab(processID, until: requests.end(in: ChromeTabReader.limit))
    } catch {
      if error.isLate { onLate() }
      return .unreadable(error.failure)
    }
  }

  private func tab(_ processID: Int32, until end: ContinuousClock.Instant) async throws(UnreadableTab) -> TabAnswer {
    let focusedWindow = focusedWindow
    guard let window = try await answer(processID, end, { focusedWindow(processID) }) else {
      throw UnreadableTab(.noWindow)
    }
    // The title of the window is the only sign of its mode that Accessibility gives, so it decides and goes no further.
    guard let title = try await answer(processID, end, { window.text(.title) }) else { throw UnreadableTab(.failed) }
    if title.hasSuffix(Self.privateEnding) { return .privateWindow }
    guard title.hasSuffix(Self.normalEnding) else { throw UnreadableTab(.failed) }
    guard let address = try await answer(processID, end, { window.text(.document) }), !address.isEmpty else {
      throw UnreadableTab(.failed)
    }
    // Accessibility does not say whether the tab loads, and the title of a tab that loads can be of the page it leaves.
    return .tab(address: address, title: nil)
  }

  private func answer<Answer: Sendable>(
    _ processID: Int32, _ end: ContinuousClock.Instant,
    _ request: @escaping @Sendable () -> Result<Answer, WindowReadFailure>
  ) async throws(UnreadableTab) -> Answer {
    let start = requests.now()
    switch await requests.answer(of: processID, until: end, by: { _ in request() }) {
    case .success(.success(let answer)): return answer
    case .success(.failure(.noPermission)): throw UnreadableTab(.noPermission)
    case .success(.failure(.noAnswer)):
      let hasRunOut = start.duration(to: requests.now()) >= AccessibilityElement.timeout
      throw hasRunOut ? .late : UnreadableTab(.failed)
    case .failure(.late): throw .late
    case .failure(.notAllowed): throw UnreadableTab(.failed)
    }
  }

  private static func focusedWindowOfSystem(_ processID: Int32) -> Result<AccessibleWindow?, WindowReadFailure> {
    Result { () throws(WindowReadFailure) in
      guard let window = try AccessibilityElement.app(processID: processID).child(kAXFocusedWindowAttribute) else {
        return nil
      }
      // `ProcessRequests` runs one request at a time, so no two threads use the element at once.
      nonisolated(unsafe) let element = window
      return AccessibleWindow { attribute in
        Result { () throws(WindowReadFailure) in try element.text(attribute.rawValue) }
      }
    }
  }
}
