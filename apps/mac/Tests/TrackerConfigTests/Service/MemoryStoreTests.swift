import Foundation
import Testing
import TrackerConfig
import TrackerCore
import TrackerStore

/// The store in memory refuses what the database refuses, so that no test passes on what could never be stored.
@Suite struct MemoryStoreTests {
  enum Kind: CaseIterable { case memory, database }

  private func withStore(_ kind: Kind, _ work: (any ConfigStoring) throws -> Void) throws {
    let folder = try TemporaryFolder()
    try withExtendedLifetime(folder) {
      switch kind {
      case .memory: try work(MemoryStore().connection(Power()))
      case .database: try work(ConfigStore(database: try TrackerDatabase(path: "\(folder.path)/tracker.sqlite")))
      }
    }
  }

  private func append(to store: any ConfigStoring, acceptedDay: LocalDay = today, applyFrom: LocalDay? = nil) throws {
    _ = try store.appendConfigVersion(
      source: emptyText, document: Config.empty, origin: .app, acceptedAt: 1, acceptedDay: acceptedDay,
      applyFrom: applyFrom, fileSHA256: "hash")
  }

  @Test(arguments: Kind.allCases, ["", "2026-02-30", "2026-1-05", "tomorrow", "12026-01-05"])
  func aTextThatIsNoDayIsRefused(kind: Kind, text: String) throws {
    try withStore(kind) { store in
      #expect(throws: (any Error).self) { try append(to: store, acceptedDay: text) }
      #expect(throws: (any Error).self) { try append(to: store, applyFrom: text) }
      #expect(try store.configHistory() == ConfigHistory(versions: []))
      #expect(try store.configFileHash() == nil)
      try append(to: store)
      let history = try store.configHistory()
      #expect(throws: (any Error).self) {
        try store.appendConfigApplyFrom(version: 1, day: text, at: 1)
      }
      #expect(try store.configHistory() == history)
    }
  }

  @Test(arguments: Kind.allCases, [0, 2]) func aVersionThatIsNotThereIsNeitherMovedNorUndone(
    kind: Kind, version: Int
  ) throws {
    try withStore(kind) { store in
      try append(to: store)
      let history = try store.configHistory()
      #expect(throws: (any Error).self) { try store.appendConfigApplyFrom(version: version, day: today, at: 1) }
      #expect(throws: (any Error).self) {
        try store.appendConfigUndo(versions: [version], at: 1, unlessBlocked: { _ in [] })
      }
      #expect(try store.configHistory() == history)
    }
  }

  @Test(arguments: Kind.allCases) func aVersionThatIsNotThereHasNoText(kind: Kind) throws {
    try withStore(kind) { store in
      try append(to: store)
      #expect(try store.configSource(version: 1) == emptyText)
      for version in [0, 2] { #expect(throws: (any Error).self) { try store.configSource(version: version) } }
    }
  }
}
