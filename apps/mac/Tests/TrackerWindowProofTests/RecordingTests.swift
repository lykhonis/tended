import Foundation
import Testing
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

  @Test func aRecordingHoldsWhatTheGuardGaveOneReadingALineInItsOwnFile() throws {
    let folder = try TemporaryFolder(prefix: "window-proof")
    let guardian = ReadingGuard(started: [41])
    let kept = Self.readings.enumerated().map { index, reading in
      guardian.reading(at: Int64(index), processID: index.isMultiple(of: 2) ? 41 : 7) {
        guard case .reading(let window) = reading.content else { return Self.unnamed }
        return window
      }
    }
    try ProofFolder(path: folder.path).record(kept, row: .terminal, app: "ghostty")
    let lines = try folder.text("recordings/4-ghostty.jsonl").split(separator: "\n")
    let read = try lines.map { try JSONDecoder().decode(TimedReading.self, from: Data($0.utf8)) }
    #expect(read == kept.map(\.timed))
    #expect(read.filter { $0.content == .skipped }.count == Self.readings.count / 2)
  }

  @Test func aSkippedReadingHoldsNothingElse() throws {
    let line = try JSONEncoder().encode(TimedReading(at: 2, content: .skipped))
    let object = try #require(JSONSerialization.jsonObject(with: line) as? [String: Any])
    #expect(Set(object.keys) == ["at", "content"])
    #expect(object["content"] as? [String: [String: String]] == ["skipped": [:]])
  }
}
