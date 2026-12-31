import Testing
import TrackerCore

@testable import TrackerStore

@Suite struct CorrectionAddTests {
  private static let first = SampleCorrections.assign("cor-1", to: "client-a", createdAt: 10)
  private static let second = SampleCorrections.exclude("cor-2", createdAt: 20)
  private static let new = SampleCorrections.assign("cor-new", to: "client-b", project: "website", createdAt: 30)
  private static let later = SampleCorrections.assign("cor-later", to: "client-a", createdAt: 40)

  private let file: TemporaryDatabase
  private let database: TrackerDatabase
  private let corrections: CorrectionStore
  private let config: ConfigStore

  init() throws {
    file = try TemporaryDatabase()
    database = try file.open()
    corrections = CorrectionStore(database: database)
    config = ConfigStore(database: database)
    try appendVersion(SampleConfig.document(rate: "50"))
    try appendVersion(Self.withClientB)
  }

  private static var withClientB: ConfigDocument {
    let first = SampleConfig.document(rate: "50")
    let clientB = ConfigClient(
      id: "client-b", name: "Client B", archived: false, terms: .defaults, projects: [], folders: [], sites: [],
      apps: [])
    return ConfigDocument(
      settings: first.settings, clients: first.clients + [clientB], ignoredFolders: [], sharedFolders: [],
      ignoredSites: [], ignoredApps: [], capture: first.capture)
  }

  private func appendVersion(_ document: ConfigDocument) throws {
    _ = try config.appendConfigVersion(
      source: "version: 1\n", document: document, origin: .file, acceptedAt: 1000, acceptedDay: "2026-01-01",
      applyFrom: nil, fileSHA256: nil)
  }

  private func undoLatest() throws {
    #expect(try config.appendConfigUndo(versions: [2], at: 9000, unlessBlocked: { _ in [] }) == .stored)
  }

  private func addNew(
    afterRead change: () throws -> Void
  ) throws -> (result: CorrectionAddResult, before: [Correction], after: [Correction]) {
    let (known, history) = (try corrections.corrections(), try config.configHistory())
    try change()
    let before = try corrections.corrections()
    let result = try corrections.add(Self.new, ifStoredAre: known, under: history)
    return (result, before, try corrections.corrections())
  }

  @Test func theFirstCorrectionIsStored() throws {
    let added = try addNew {}
    #expect(added.result == .added && added.after == [Self.new])
  }

  @Test func aCorrectionIsStoredBesideTheKnownOnes() throws {
    try corrections.add(Self.first)
    try corrections.add(Self.second)
    try corrections.revert(correctionID: Self.first.id, at: 25)
    let added = try addNew {}
    #expect(added.result == .added && added.after == added.before + [Self.new])
  }

  @Test func anotherCorrectionSinceRefusesIt() throws {
    try corrections.add(Self.first)
    let refused = try addNew { try corrections.add(Self.later) }
    #expect(refused.result == .correctionsChanged && refused.after == [Self.first, Self.later])
  }

  @Test func aCorrectionRevertedSinceRefusesIt() throws {
    try corrections.add(Self.first)
    let refused = try addNew { try corrections.revert(correctionID: Self.first.id, at: 50) }
    #expect(refused.result == .correctionsChanged && refused.after == refused.before)
    #expect(refused.after.map(\.id) == [Self.first.id])
  }

  @Test func aVersionAppendedSinceRefusesIt() throws {
    let refused = try addNew { try appendVersion(Self.withClientB) }
    #expect(refused.result == .configChanged && refused.after.isEmpty)
  }

  @Test func anUndoOfTheVersionThatAddedItsClientRefusesIt() throws {
    let refused = try addNew { try undoLatest() }
    #expect(refused.result == .configChanged && refused.after.isEmpty)
    #expect(try config.configHistory().current.clients.map(\.id) == ["client-a"])
  }

  @Test func anotherStartDayOfAVersionRefusesIt() throws {
    let refused = try addNew { try config.appendConfigApplyFrom(version: 2, day: "2025-12-01", at: 9000) }
    #expect(refused.result == .configChanged && refused.after.isEmpty)
  }

  @Test func whenBothChangedTheCorrectionsAreNamed() throws {
    let refused = try addNew {
      try corrections.add(Self.later)
      try undoLatest()
    }
    #expect(refused.result == .correctionsChanged && refused.after == [Self.later])
  }

  @Test func theSameCorrectionStoredBeforeIsAddedAndStaysOne() throws {
    let repeated = try addNew { try corrections.add(Self.new) }
    #expect(repeated.result == .added && repeated.after == [Self.new])
  }

  @Test func theSameCorrectionStoredBeforeIsAddedWhateverElseChanged() throws {
    let repeated = try addNew {
      try corrections.add(Self.new)
      try corrections.add(Self.later)
      try appendVersion(Self.withClientB)
    }
    #expect(repeated.result == .added && repeated.after == [Self.new, Self.later])
  }

  @Test func theSameCorrectionStoredAndRevertedIsNotAddedAgain() throws {
    let refused = try addNew {
      try corrections.add(Self.new)
      try corrections.revert(correctionID: Self.new.id, at: 50)
    }
    #expect(refused.result == .correctionsChanged && refused.after == refused.before)
    #expect(refused.after.map(\.revertedAt) == [50])
  }

  @Test(arguments: [
    (
      "INSERT INTO correction (id, kind, session_id, created_at) VALUES ('cor-other', 'exclude', 'ses_first', 40)",
      CorrectionAddResult.correctionsChanged, ["cor-other"]
    ),
    ("INSERT INTO config_action (version, kind, at) VALUES (2, 'undo', 9000)", .configChanged, []),
  ])
  func aChangeJustBeforeTheTransactionRefusesIt(
    change: String, result: CorrectionAddResult, stored: [String]
  ) throws {
    let history = try config.configHistory()
    let plain = try PlainConnection(path: file.path)
    let transactions = Counter()
    whenAStatementStarts { statement in
      guard statement.hasPrefix("BEGIN"), transactions.next() == 2 else { return }
      #expect(throws: Never.self) { try plain.execute(change) }
    }
    #expect(try corrections.add(Self.new, ifStoredAre: [], under: history) == result)
    #expect(try corrections.corrections().map(\.id) == stored)
  }

  @Test func noOtherConnectionWritesBetweenTheComparisonAndTheInsert() throws {
    let history = try config.configHistory()
    let plain = try PlainConnection(path: file.path)
    try plain.execute("PRAGMA busy_timeout = 0")
    let inserts = Counter()
    whenAStatementStarts { statement in
      guard statement.contains("INSERT INTO correction") else { return }
      _ = inserts.next()
      #expect(throws: PlainSQLError.self) { try plain.execute("BEGIN IMMEDIATE") }
    }
    #expect(try corrections.add(Self.new, ifStoredAre: [], under: history) == .added)
    #expect(inserts.count == 1)
  }

  private func whenAStatementStarts(_ act: @escaping (String) -> Void) {
    database.queue.inDatabase { db in db.trace { act("\($0)") } }
  }
}

private final class Counter {
  private(set) var count = 0

  func next() -> Int {
    count += 1
    return count
  }
}
