import Dispatch
import Synchronization
import Testing
import TrackerCore

@testable import TrackerCollect

private final class FakeChromeWindow: Sendable {
  private let title: Result<String?, WindowReadFailure>
  private let document: Result<String?, WindowReadFailure>
  private let list = Mutex<[String]>([])

  init(title: Result<String?, WindowReadFailure>, document: Result<String?, WindowReadFailure>) {
    self.title = title
    self.document = document
  }

  var asked: [String] { list.withLock { $0 } }

  func focused(_ processID: Int32) -> Result<AccessibleWindow?, WindowReadFailure> {
    list.withLock { $0.append("window of \(processID)") }
    return .success(
      AccessibleWindow { attribute in
        self.list.withLock { $0.append(attribute.rawValue) }
        return attribute == .title ? self.title : self.document
      })
  }
}

@Suite(.timeLimit(.minutes(1))) struct ChromeAccessibilityTabReaderTests {
  private static let address = "http://one.example/a?b=c"

  private func reader(
    _ focused: @escaping ChromeAccessibilityTabReader.FocusedWindow,
    mayRead: @escaping @Sendable (Int32) -> Bool = { _ in true },
    after: @escaping ProcessRequests.After = { _, _ in }
  ) -> ChromeAccessibilityTabReader {
    ChromeAccessibilityTabReader(
      requests: .withStillClock(mayRead: mayRead, after: after), focusedWindow: focused)
  }

  private func answer(
    title: Result<String?, WindowReadFailure>, document: Result<String?, WindowReadFailure> = .success(address)
  ) async -> (answer: TabAnswer, asked: [String]) {
    let window = FakeChromeWindow(title: title, document: document)
    return (await reader(window.focused).activeTab(processID: 41), window.asked)
  }

  @Test func ofANormalWindowOnlyItsTitleAndThenItsDocumentAreAskedAndNoElementInIt() async {
    let (answer, asked) = await answer(title: .success("Sample - Google Chrome"))
    #expect(answer == .tab(address: Self.address, title: nil))
    #expect(asked == ["window of 41", "AXTitle", "AXDocument"])
    #expect(AccessibleWindow.Attribute.allCases.map(\.rawValue) == ["AXTitle", "AXDocument"])
  }

  @Test(arguments: ["Sample - Google Chrome (Incognito)", "A - Google Chrome - Google Chrome (Incognito)"])
  func ofAPrivateWindowNoAddressIsAsked(title: String) async {
    let (answer, asked) = await answer(title: .success(title))
    #expect(answer == .privateWindow)
    #expect(asked == ["window of 41", "AXTitle"])
  }

  @Test(arguments: [
    nil, "", "Sample", "Sample - Google Chrome (Navigation privée)", "Sample - Google Chrome - Inkognito",
    "Sample - Google Chrome - Work", "Sample - Google Chrome ",
  ])
  func aWindowWhoseModeIsNotSaidIsUnreadableAndItsAddressIsNotAsked(title: String?) async {
    let (answer, asked) = await answer(title: .success(title))
    #expect(answer == .unreadable(.failed))
    #expect(asked == ["window of 41", "AXTitle"])
  }

  @Test func whatCannotBeReadIsNamed() async {
    let normal = Result<String?, WindowReadFailure>.success("Sample - Google Chrome")
    #expect(await answer(title: .failure(.noPermission)).answer == .unreadable(.noPermission))
    #expect(await answer(title: .failure(.noAnswer)).answer == .unreadable(.failed))
    #expect(await answer(title: normal, document: .failure(.noAnswer)).answer == .unreadable(.failed))
    #expect(await answer(title: normal, document: .success(nil)).answer == .unreadable(.failed))
    #expect(await answer(title: normal, document: .success("")).answer == .unreadable(.failed))
    #expect(await reader { _ in .success(nil) }.activeTab(processID: 41) == .unreadable(.noWindow))
    #expect(await reader { _ in .failure(.noPermission) }.activeTab(processID: 41) == .unreadable(.noPermission))
  }

  @Test(arguments: [(249, 0), (250, 1), (600, 1)])
  func anAppThatDoesNotAnswerInTimeIsToldAsLate(milliseconds: Int, times: Int) async {
    let time = Mutex(ContinuousClock.now)
    let told = Mutex(0)
    let reader = ChromeAccessibilityTabReader(
      requests: ProcessRequests(mayRead: { _ in true }, now: { time.withLock { $0 } }, after: { _, _ in }),
      onLate: { told.withLock { $0 += 1 } },
      focusedWindow: { _ in
        time.withLock { $0 += .milliseconds(milliseconds) }
        return .failure(.noAnswer)
      })
    #expect(await reader.activeTab(processID: 41) == .unreadable(.failed))
    #expect(told.withLock { $0 } == times)
  }

  @Test(arguments: 0...2) func theQuestionIsAskedBeforeEachRequest(allowed: Int) async {
    let window = FakeChromeWindow(title: .success("Sample - Google Chrome"), document: .success(Self.address))
    let left = Mutex(allowed)
    let reader = reader(
      window.focused,
      mayRead: { _ in
        left.withLock { left in
          left -= 1
          return left >= 0
        }
      })
    #expect(await reader.activeTab(processID: 41) == .unreadable(.failed))
    #expect(window.asked.count == allowed)
  }

  @Test func aRequestThatNeverEndsEndsTheReading() async {
    let limit = HeldLimit()
    let gate = DispatchSemaphore(value: 0)
    let reader = reader(
      { _ in
        gate.wait()
        return .success(nil)
      }, after: limit.hold)
    async let answer = reader.activeTab(processID: 41)
    limit.passAll()
    #expect(await answer == .unreadable(.failed))
    gate.signal()
  }
}
