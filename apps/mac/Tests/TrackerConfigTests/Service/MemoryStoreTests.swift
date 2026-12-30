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
        try store.appendConfigAction(version: 1, kind: .applyFrom, day: text, at: 1)
      }
      #expect(try store.configHistory() == history)
    }
  }

  @Test(
    arguments: Kind.allCases,
    [(1, .applyFrom, nil), (1, .undo, today), (0, .undo, nil), (2, .undo, nil), (2, .applyFrom, today)]
      as [(Int, ConfigActionKind, LocalDay?)])
  func anActionThatSaysNothingClearIsRefused(kind: Kind, action: (Int, ConfigActionKind, LocalDay?)) throws {
    try withStore(kind) { store in
      try append(to: store)
      let history = try store.configHistory()
      #expect(throws: (any Error).self) {
        try store.appendConfigAction(version: action.0, kind: action.1, day: action.2, at: 1)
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
