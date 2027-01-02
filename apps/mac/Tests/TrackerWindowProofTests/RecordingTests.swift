import Foundation
import Testing
import TrackerCollect
import TrackerCore
import TrackerTestSupport

@testable import TrackerWindowProof

@Suite struct RecordingTests {
  private static func reading(_ tab: TabAnswer?) -> TimedReading {
    TimedReading(
      at: 1_767_600_000_000,
      content: .reading(
        WindowReading(
          app: "dev.example.browser", appName: "Browser", webAddressApps: ["com.google.Chrome"],
          declaresWebAddresses: false, manifestParent: nil, startAddress: nil, title: "Tended proof\nof two lines",
          document: "/private/tmp/tended-proof", documentKind: .folder, tab: tab)))
  }

  private static let unnamed = WindowReading(
    app: nil, appName: nil, webAddressApps: [], declaresWebAddresses: true, manifestParent: "dev.example.parent",
    startAddress: "http://allowed.localhost/", title: nil, document: nil, documentKind: nil, tab: nil)

  private static let readings: [TimedReading] =
    [
      nil, .tab(address: "http://allowed.localhost/", title: "Tended proof"),
      .tab(address: "http://allowed.localhost/", title: nil), .privateWindow, .unreadable(.noPermission),
      .unreadable(.noWindow), .unreadable(.changed), .unreadable(.failed),
    ].map(reading) + [
      TimedReading(at: 1, content: .reading(unnamed)),
      TimedReading(at: 2, content: .skipped),
    ]

  @Test(arguments: readings)
  func aReadingIsReadAsItWasWritten(reading: TimedReading) throws {
    #expect(try JSONDecoder().decode(TimedReading.self, from: JSONEncoder().encode(reading)) == reading)
  }

  @Test func aRecordingHoldsWhatTheGuardGaveOneReadingALineInItsOwnFile() async throws {
    let folder = try TemporaryFolder(prefix: "window-proof")
    let guardian = ReadingGuard(processes: FakeProcesses([41: 100]).table)
    let windows = InventedWindows(folder: "/private/tmp", names: ["Tended proof\nof two lines"], form: .oneName)
    guardian.enter(41, startedAt: 100, showing: windows)
    guard case .reading(let window) = Self.reading(nil).content else { return }
    var kept: [GuardedReading] = []
    for (index, processID) in ([41, 7, 41] as [Int32]).enumerated() {
      let app = FrontApp(
        processID: processID, bundleID: nil, name: nil, declaresWebAddresses: false, manifestParent: nil,
        startAddress: nil)
      kept.append(
        await guardian.reading(at: Int64(index), of: app) { _ in TakenReading(reading: window, failure: nil) })
    }
    try ProofFolder(path: folder.path).record(kept, row: .editor, name: "vscode")
    let lines = try folder.text("recordings/3-vscode.jsonl").split(separator: "\n")
    let read = try lines.map { try JSONDecoder().decode(TimedReading.self, from: Data($0.utf8)) }
    #expect(read == kept.map(\.timed))
    #expect(read.map(\.content) == [.reading(window), .skipped, .reading(window)])
  }

  @Test func aSkippedReadingHoldsNothingElse() throws {
    let line = try JSONEncoder().encode(TimedReading(at: 2, content: .skipped))
    let object = try #require(JSONSerialization.jsonObject(with: line) as? [String: Any])
    #expect(Set(object.keys) == ["at", "content"])
    #expect(object["content"] as? [String: [String: String]] == ["skipped": [:]])
  }
}
