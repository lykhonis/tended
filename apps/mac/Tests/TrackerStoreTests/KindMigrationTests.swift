import Testing
import TrackerCore
import TrackerStore

/// An app fails while it reads a kind or a source it does not know, so a new one comes with a migration.
@Suite struct KindMigrationTests {
  private static let kinds: [ObservationKind: String] = [
    .sessionSeen: "recording", .sessionRemoved: "recording", .promptSent: "recording", .runStarted: "recording",
    .runAlive: "recording", .runEnded: "recording", .responseFinished: "recording", .ownerAsked: "recording",
    .ownerAnswered: "recording", .resultViewed: "recording", .viewChanged: "recording", .viewAlive: "recording",
    .viewClosed: "recording", .spoolOpened: "recording", .spoolDropped: "recording", .spoolClosed: "recording",
    .inputMinute: "recording", .screenLocked: "recording", .screenUnlocked: "recording", .systemSlept: "recording",
    .systemWoke: "recording", .timezoneChanged: "recording", .pinStarted: "recording", .pinEnded: "recording",
    .windowFront: "windows-and-chrome",
  ]
  private static let sources: [ObservationSource: String] = [
    .server: "recording", .terminal: "recording", .historyImport: "recording", .presence: "recording",
    .manual: "recording", .window: "windows-and-chrome",
  ]

  @Test func everyKindNamesTheMigrationItCameWith() {
    #expect(Set(Self.kinds.keys) == Set(ObservationKind.allCases))
  }

  @Test func everySourceNamesTheMigrationItCameWith() {
    #expect(Set(Self.sources.keys) == Set(ObservationSource.allCases))
  }

  @Test func everyNamedMigrationIsRegistered() throws {
    let file = try TemporaryDatabase()
    _ = try file.open()
    let rows = try PlainConnection(path: file.path).rows("SELECT identifier FROM grdb_migrations")
    let registered = Set(rows.compactMap { $0[0] })
    #expect(Set(Self.kinds.values).union(Self.sources.values).isSubset(of: registered))
  }
}
