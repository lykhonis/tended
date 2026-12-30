import Foundation
import Testing
import TrackerCore
import TrackerStore

@Suite struct ConfigUndoTests {
  private let file: TemporaryDatabase
  private let store: ConfigStore
  private let corrections: CorrectionStore
  private let plain: PlainConnection

  init() throws {
    file = try TemporaryDatabase()
    let database = try file.open()
    store = ConfigStore(database: database)
    corrections = CorrectionStore(database: database)
    plain = try PlainConnection(path: file.path)
    for number in 1...3 {
      _ = try store.appendConfigVersion(
        source: "version: 1 # \(number)\n", document: SampleConfig.document(rate: "\(number)"), origin: .file,
        acceptedAt: 1000, acceptedDay: "2026-01-01", applyFrom: nil, fileSHA256: nil)
    }
  }

  private func actions() throws -> [[String?]] {
    try plain.rows("SELECT version, kind, day, at FROM config_action ORDER BY version")
  }

  @Test func everyVersionIsUndoneAtTheSameTime() throws {
    #expect(try store.appendConfigUndo(versions: [2, 3], at: 9000, unlessBlocked: { _ in [] }) == .stored)
    #expect(try actions() == [["2", "undo", nil, "9000"], ["3", "undo", nil, "9000"]])
    #expect(try store.configHistory().inForce?.version == 1)
  }

  @Test func aVersionThatDoesNotExistLeavesTheOthersInForce() throws {
    #expect(throws: (any Error).self) {
      try store.appendConfigUndo(versions: [3, 4], at: 9000, unlessBlocked: { _ in [] })
    }
    #expect(try actions().isEmpty)
    #expect(try store.configHistory().inForce?.version == 3)
  }

  @Test func noVersionStoresNothing() throws {
    #expect(try store.appendConfigUndo(versions: [], at: 9000, unlessBlocked: { _ in [] }) == .stored)
    #expect(try actions().isEmpty)
  }

  @Test func aBlockerFromTheReferencesOfThatMomentStoresNothing() throws {
    try corrections.add(SampleCorrections.assign("cor-1", to: "client-b", project: "website"))
    let outcome = try store.appendConfigUndo(versions: [2, 3], at: 9000) { references in
      references == ConfigReferences(clientIDs: ["client-b"], projectIDs: ["client-b": ["website"]])
        ? ["client-b"] : []
    }
    #expect(outcome == .blocked(["client-b"]))
    #expect(try actions().isEmpty)
  }

  @Test func aCorrectionDuringTheCheckIsStoredAfterTheUndo() throws {
    try plain.execute(
      """
      CREATE TRIGGER late BEFORE INSERT ON correction WHEN (SELECT count(*) FROM config_action) = 0
      BEGIN SELECT RAISE(ABORT, 'before the undo'); END
      """)
    let began = DispatchSemaphore(value: 0)
    let ended = DispatchSemaphore(value: 0)
    let outcome = try store.appendConfigUndo(versions: [2, 3], at: 9000) { [corrections] _ in
      Thread {
        began.signal()
        #expect(throws: Never.self) { try corrections.add(SampleCorrections.assign("cor-1", to: "client-b")) }
        ended.signal()
      }.start()
      #expect(began.wait(timeout: .now() + .seconds(10)) == .success)
      #expect(ended.wait(timeout: .now() + .milliseconds(100)) == .timedOut)
      return []
    }
    #expect(outcome == .stored)
    #expect(ended.wait(timeout: .now() + .seconds(10)) == .success)
    #expect(try corrections.corrections().map(\.id) == ["cor-1"])
  }
}
