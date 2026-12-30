import Foundation
import Testing
import TrackerCore
import TrackerStore

@Suite struct ConfigStoreTests {
  private let file: TemporaryDatabase
  private let database: TrackerDatabase
  private let store: ConfigStore
  private let plain: PlainConnection

  init() throws {
    file = try TemporaryDatabase()
    database = try file.open()
    store = ConfigStore(database: database)
    plain = try PlainConnection(path: file.path)
  }

  /// `number` gives the version its text, its rate and its times.
  @discardableResult
  private func append(
    _ number: Int, origin: ConfigOrigin = .file, applyFrom: LocalDay? = nil, hash: String? = nil
  ) throws -> Int {
    try store.appendConfigVersion(
      source: "version: 1 # \(number)\n", document: SampleConfig.document(rate: "\(number).0001"), origin: origin,
      acceptedAt: Int64(number) * 1000, acceptedDay: "2026-01-0\(number)", applyFrom: applyFrom, fileSHA256: hash)
  }

  private func refuse(_ table: String) throws {
    try plain.execute(
      "CREATE TRIGGER refuse BEFORE INSERT ON \(table) BEGIN SELECT RAISE(ABORT, 'refused by a test'); END")
  }

  // MARK: Versions

  @Test func versionsAreNumberedFromOneAndKeepTheirText() throws {
    #expect(try append(1) == 1)
    #expect(try append(2) == 2)
    #expect(try append(3) == 3)
    #expect(try store.configSource(version: 2) == "version: 1 # 2\n")
    #expect(throws: ConfigStoreError.unknownVersion(4)) { try store.configSource(version: 4) }
  }

  @Test func aVersionIsStoredFieldForField() throws {
    try append(1, origin: .app)
    let document = String(decoding: Config.encode(SampleConfig.document(rate: "1.0001")), as: UTF8.self)
    #expect(
      try plain.rows("SELECT * FROM config_version")
        == [["1", "version: 1 # 1\n", document, "app", "1000", "2026-01-01"]])
    #expect(try plain.rows("SELECT * FROM config_action").isEmpty)
    #expect(try store.configFileHash() == nil)
  }

  @Test func aVersionIsStoredWithItsDay() throws {
    try append(1, applyFrom: "2025-12-01")
    #expect(
      try plain.rows("SELECT version, kind, day, at FROM config_action") == [["1", "apply_from", "2025-12-01", "1000"]])
  }

  @Test func withoutItsDayAVersionIsNotStored() throws {
    try refuse("config_action")
    #expect(throws: (any Error).self) { try append(1, applyFrom: "2025-12-01", hash: "hash") }
    for table in ["config_version", "config_action", "config_file"] {
      #expect(try plain.dump(table).isEmpty, "\(table)")
    }
    try plain.execute("DROP TRIGGER refuse")
    #expect(try append(1, applyFrom: "2025-12-01", hash: "hash") == 1)
  }

  @Test func withoutItsHashAVersionIsNotStored() throws {
    try append(1, hash: "first")
    try refuse("config_file")
    #expect(throws: (any Error).self) { try append(2, applyFrom: "2025-12-01", hash: "second") }
    #expect(try plain.rows("SELECT version FROM config_version") == [["1"]])
    #expect(try plain.dump("config_action").isEmpty)
    #expect(try store.configFileHash() == "first")
  }

  @Test func theHashIsKeptWithAVersionOnlyWhenItIsGiven() throws {
    try append(1, hash: "first")
    #expect(try store.configFileHash() == "first")
    try append(2, origin: .app)
    #expect(try store.configFileHash() == "first")
    try append(3, hash: "third")
    #expect(try store.configFileHash() == "third")
  }

  @Test func theHashIsNilAtFirstAndThenTheOneSetLast() throws {
    #expect(try store.configFileHash() == nil)
    try store.setConfigFileHash("first")
    try store.setConfigFileHash("second")
    #expect(try store.configFileHash() == "second")
    #expect(try plain.rows("SELECT * FROM config_file") == [["1", "second"]])
  }

  // MARK: Actions and history

  @Test func anEmptyStoreHasAnEmptyHistory() throws {
    #expect(try store.configHistory() == ConfigHistory(versions: []))
  }

  @Test func theHistoryHasTheLatestDayAndTheUndoneMarkOfEachVersion() throws {
    try append(1, origin: .app)
    try append(2, applyFrom: "2025-12-02")
    try append(3)
    try append(4)
    try store.appendConfigAction(version: 2, kind: .applyFrom, day: "2025-11-02", at: 9000)
    // Stored last, although the clock says it came before.
    try store.appendConfigAction(version: 2, kind: .applyFrom, day: "2026-02-02", at: 8000)
    try store.appendConfigAction(version: 3, kind: .undo, day: nil, at: 9500)
    try store.appendConfigAction(version: 3, kind: .applyFrom, day: "2025-10-03", at: 9600)

    let days = ["2026-01-01", "2026-02-02", "2025-10-03", "2026-01-04"]
    let expected = (1...4).map { number in
      ConfigVersion(
        version: number, document: SampleConfig.document(rate: "\(number).0001"), origin: number == 1 ? .app : .file,
        acceptedAt: Int64(number) * 1000, appliesFrom: days[number - 1], undone: number == 3)
    }
    #expect(try store.configHistory() == ConfigHistory(versions: expected))
  }

  @Test(
    arguments: [
      (1, ConfigActionKind.applyFrom, nil), (1, .undo, "2026-01-01"), (2, .undo, nil), (2, .applyFrom, "2026-01-01"),
    ] as [(Int, ConfigActionKind, LocalDay?)])
  func anActionThatSaysNothingClearIsRefused(version: Int, kind: ConfigActionKind, day: LocalDay?) throws {
    try append(1)
    #expect(throws: (any Error).self) {
      try store.appendConfigAction(version: version, kind: kind, day: day, at: 9000)
    }
    #expect(try plain.dump("config_action").isEmpty)
  }

  @Test(arguments: [
    "", "2026-02-30", "2026-1-05", "05.01.2026", "2026-01-05 ", "2026-13-01", "tomorrow", "10000-01-01", "-001-01-01",
  ])
  func aTextThatIsNoDayIsRefused(text: String) throws {
    try append(1)
    let versions = try plain.dump("config_version")
    #expect(throws: NoSuchDay(text: text)) {
      try store.appendConfigVersion(
        source: "", document: SampleConfig.document(rate: "1"), origin: .app, acceptedAt: 1, acceptedDay: text,
        applyFrom: "2026-01-01", fileSHA256: nil)
    }
    #expect(throws: NoSuchDay(text: text)) { try append(2, applyFrom: text) }
    #expect(throws: NoSuchDay(text: text)) {
      try store.appendConfigAction(version: 1, kind: .applyFrom, day: text, at: 1)
    }
    #expect(try plain.dump("config_version") == versions)
    #expect(try plain.dump("config_action").isEmpty)
  }

  @Test(arguments: ["0001-01-01", "2024-02-29", "9999-12-31"])
  func everyDayThatExistsIsAccepted(day: LocalDay) throws {
    #expect(try append(1, applyFrom: day) == 1)
  }

  /// A rate that a floating-point number does not hold comes back digit for digit.
  @Test(arguments: ["98765432109876.5432", "0.1", "49.4001", "0.0001"])
  func aRateIsStoredExactly(text: String) throws {
    let document = SampleConfig.document(rate: text)
    _ = try store.appendConfigVersion(
      source: "", document: document, origin: .app, acceptedAt: 1, acceptedDay: "2026-01-01", applyFrom: nil,
      fileSHA256: nil)
    #expect(try store.configHistory().current.clients.first?.terms.rate?.perHour == Decimal(string: text))
    #expect(
      try plain.rows("SELECT instr(document, '\"perHour\":\(text)}') > 0 FROM config_version") == [["1"]])
  }

  @Test func aStoredDocumentThatCannotBeReadIsAnError() throws {
    try plain.execute("INSERT INTO config_version VALUES (1, '', '{}', 'app', 1, '2026-01-01')")
    #expect(throws: DecodingError.self) { try store.configHistory() }
  }

  // MARK: References

  @Test func anEmptyStoreNamesNothing() throws {
    #expect(try store.configReferences() == ConfigReferences(clientIDs: [], projectIDs: [:]))
  }

  @Test func correctionsPinsAndSavedReportsNameTheirClientsAndProjects() throws {
    let corrections = CorrectionStore(database: database)
    try corrections.add(SampleCorrections.assign("cor-1", to: "corrected", project: "website"))
    try corrections.add(SampleCorrections.assign("cor-2", to: "reverted", project: "app"))
    try corrections.revert(correctionID: "cor-2", at: 60)
    try corrections.add(SampleCorrections.exclude("cor-3"))
    let pins: [ObservationData] = [
      .pinStarted(clientID: "pinned", projectID: "website"), .pinStarted(clientID: "pinned", projectID: "app"),
      .pinStarted(clientID: "corrected", projectID: nil), .pinEnded,
    ]
    _ = try ObservationStore(database: database).insert(
      pins.enumerated().map { place, data in
        Observation(id: "pin-\(place)", source: .manual, at: 1000, sessionID: nil, data: data)
      }, receivedAt: 1)
    let snapshots = SnapshotStore(database: database)
    try snapshots.saveSnapshot(
      ReportSnapshot(
        id: "report-1", clientID: "reported", startDay: "2026-01-01", endDay: "2026-01-31",
        lines: [
          SampleReport.line(client: "reported", project: nil), SampleReport.line(client: "reported", project: "app"),
        ],
        createdAt: 1))
    try snapshots.saveSnapshot(
      ReportSnapshot(
        id: "report-2", clientID: "without-lines", startDay: "2026-01-01", endDay: "2026-01-31", lines: [],
        createdAt: 1))
    #expect(
      try store.configReferences()
        == ConfigReferences(
          clientIDs: ["corrected", "reverted", "pinned", "reported", "without-lines"],
          projectIDs: [
            "corrected": ["website"], "reverted": ["app"], "pinned": ["website", "app"], "reported": ["app"],
          ]))
  }
}
