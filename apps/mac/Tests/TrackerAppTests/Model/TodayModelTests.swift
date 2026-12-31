import Foundation
import Synchronization
import Testing
import TrackerCore
import TrackerStore

@testable import TrackerApp

struct InventedDay {
  static let day = "2026-01-15"
  static let range = TimeRange(start: 1_768_435_200_000, end: 1_768_521_600_000)
  static let clientA = client("client-a", folder: "/work/a")
  static let clientB = client("client-b", folder: "/work/b")

  private(set) var observations: [Observation] = []
  var appRuns = [AppRun(startedAt: at("08:00"), lastAliveAt: at("12:00"), stoppedAt: nil)]
  var corrections: [Correction] = []
  var clients = [clientA, clientB]

  init() { add(.timezoneChanged(identifier: "GMT"), from: .presence, at: "00:00") }

  static func at(_ clock: String) -> Int64 {
    let parts = clock.split(separator: ":").map { Int64($0) ?? 0 }
    let seconds = (parts + [0]).prefix(3).reduce(0) { $0 * 60 + $1 }
    return range.start + seconds * 1000
  }

  static func client(_ id: String, folder: String, archived: Bool = false) -> ConfigClient {
    ConfigClient(
      id: id, name: id, archived: archived, terms: .defaults, projects: [],
      folders: [ConfigFolder(path: folder, projectID: nil)], sites: [], apps: [])
  }

  static func document(_ clients: [ConfigClient]) -> ConfigDocument {
    ConfigDocument(
      settings: .defaults, clients: clients, ignoredFolders: [], sharedFolders: [], ignoredSites: [], ignoredApps: [],
      capture: .defaults)
  }

  mutating func add(
    _ data: ObservationData, from source: ObservationSource = .server, session: String? = nil, at clock: String
  ) {
    add(data, from: source, session: session, at: Self.at(clock))
  }

  private mutating func add(
    _ data: ObservationData, from source: ObservationSource, session: String?, at moment: Int64
  ) {
    let id = String(format: "id-%05d", observations.count)
    observations.append(Observation(id: id, source: source, at: moment, sessionID: session, data: data))
  }

  mutating func seen(_ session: String, in folder: String, title: String? = nil, at clock: String = "08:30") {
    add(.sessionSeen(SessionFacts(directory: folder, title: title)), session: session, at: clock)
  }

  private func minutes(_ from: String, _ until: String) -> StrideThrough<Int64> {
    stride(from: Self.at(from), through: Self.at(until), by: Int(ClockMinute.milliseconds))
  }

  mutating func input(from start: String, until end: String) {
    for minute in minutes(start, end) {
      add(.inputMinute(lastInputAt: minute), from: .presence, session: nil, at: minute)
    }
  }

  mutating func view(_ session: String?, _ focus: TerminalFocus = .focused, at clock: String) {
    add(.viewChanged(instanceID: "win-1", focus: focus), from: .terminal, session: session, at: clock)
  }

  mutating func inFront(_ session: String, from start: String, until end: String) {
    view(session, at: start)
    for minute in minutes(start, end) {
      add(.viewAlive(instanceID: "win-1"), from: .terminal, session: session, at: minute)
    }
  }

  mutating func agent(_ session: String, from start: String, until end: String, isOver: Bool = true) {
    add(.runStarted, session: session, at: start)
    for minute in minutes(start, end) { add(.runAlive, from: .server, session: session, at: minute) }
    if isOver { add(.runEnded(outcome: .succeeded), session: session, at: end) }
  }

  func input(range: TimeRange = Self.range, now: Int64 = at("12:00")) -> CalculationInput {
    let version = ConfigVersion(
      version: 1, document: Self.document(clients), origin: .file, acceptedAt: 1, appliesFrom: "2026-01-01",
      undone: false)
    return CalculationInput(
      observations: observations, imports: [], appRuns: appRuns, corrections: corrections,
      config: ConfigHistory(versions: [version]), range: range, now: now)
  }

  func store(in database: TrackerDatabase) throws {
    _ = try ObservationStore(database: database).insert(observations, receivedAt: 1)
    let runs = RunStore(database: database)
    for run in appRuns {
      let id = try runs.startRun(at: run.startedAt)
      try runs.runAlive(id: id, at: run.lastAliveAt)
      if let stoppedAt = run.stoppedAt { try runs.stopRun(id: id, at: stoppedAt) }
    }
    if !clients.isEmpty { try Self.store(clients, in: database) }
  }

  static func store(_ clients: [ConfigClient], in database: TrackerDatabase) throws {
    _ = try ConfigStore(database: database).appendConfigVersion(
      source: "version: 1\n", document: document(clients), origin: .file, acceptedAt: 1, acceptedDay: "2026-01-01",
      applyFrom: nil, fileSHA256: nil)
  }

  static func ofWork() -> InventedDay {
    var day = InventedDay()
    day.seen("ses-copy", in: "/work/a", title: "Site copy")
    day.inFront("ses-copy", from: "09:00", until: "10:00")
    day.input(from: "09:00", until: "10:00")
    day.view("ses-copy", .notFocused, at: "10:00")
    day.seen("ses-agent", in: "/work/a", title: "Site layout")
    day.agent("ses-agent", from: "10:30", until: "11:30")
    day.seen("ses-tools", in: "/play/tools", title: "Tidy up")
    day.inFront("ses-tools", from: "11:35", until: "11:45")
    day.seen("ses-notes", in: "/play/notes")
    day.inFront("ses-notes", from: "11:45", until: "11:50")
    day.input(from: "11:35", until: "11:50")
    day.view("ses-notes", .notFocused, at: "11:50")
    return day
  }
}

@MainActor struct StoredToday {
  let database: TrackerDatabase
  let now = SharedValue(InventedDay.at("12:00"))
  let minutes = Looks()
  let model: TodayModel
  let actions: Actions

  init(_ day: InventedDay) throws {
    database = try TrackerDatabase(path: ":memory:")
    try day.store(in: database)
    model = TodayModel(
      calculation: CalculationLoader(database: database), now: { [now] in now.value }, time: LocalTime(timeZone: .gmt),
      pace: .zero, wait: { [minutes] in if $0 != .zero { try await minutes.next() } })
    actions = Actions(
      corrections: CorrectionStore(database: database), observations: ObservationStore(database: database),
      now: { [now] in now.value })
  }

  func result() throws -> CalculationResult {
    Calculation.run(
      try CalculationLoader(database: database).calculationInput(
        range: InventedDay.range, now: now.value, config: nil))
  }

  func show() async {
    model.appeared()
    await until { model.input != nil }
  }
}

@MainActor @Suite struct TodayModelTests {
  @Test func itShowsTheValuesOfTheCoreUnchanged() async throws {
    let today = try StoredToday(.ofWork())
    #expect(today.model.nowState == nil && today.model.totals == nil)
    await today.show()
    let result = try today.result()
    #expect(today.model.nowState == result.now)
    #expect(today.model.totals == Billing.totals(lines: result.lines))
    #expect(today.model.totals?.map(\.clientID) == ["client-a"])
    #expect(today.model.totals?.first?.attentionHours == 1 && today.model.totals?.first?.agentHours == 1)
    #expect(today.model.failure == nil)
  }

  @Test func itCalculatesAgainAfterAWrite() async throws {
    let today = try StoredToday(.ofWork())
    await today.show()
    try CorrectionStore(database: today.database).add(
      Correction(
        id: "cor-1", kind: .assign, sessionID: "ses-tools", startAt: nil, endAt: nil, clientID: "client-b",
        projectID: nil, createdAt: today.now.value, revertedAt: nil))
    await until { today.model.totals?.count == 2 }
    #expect(today.model.totals == Billing.totals(lines: try today.result().lines))
    #expect(today.model.totals?.map(\.clientID) == ["client-a", "client-b"])
  }

  @Test func itCalculatesAgainEachMinute() async throws {
    let today = try StoredToday(.ofWork())
    await today.show()
    let later = InventedDay.at("12:01")
    today.now.value = later
    await today.minutes.again()
    await until { today.model.input?.now == later }
    #expect(today.model.input?.now == later)
  }

  @Test func theFiguresAreThoseOfTheCalculationWhateverItGives() async {
    var other = InventedDay()
    other.seen("ses-b", in: "/work/b")
    other.inFront("ses-b", from: "09:00", until: "09:30")
    other.input(from: "09:00", until: "09:30")
    other.seen("ses-x", in: "/play/x")
    other.inFront("ses-x", from: "11:30", until: "12:00")
    other.input(from: "11:30", until: "12:00")
    let result = Calculation.run(other.input())
    let model = TodayModel(
      calculation: FakeLoader(.ofWork()), now: { InventedDay.at("12:00") }, time: LocalTime(timeZone: .gmt),
      run: { _ in result })
    model.appeared()
    await until { model.input != nil }
    #expect(model.totals?.map(\.clientID) == ["client-b"])
    #expect(model.totals == Billing.totals(lines: result.lines))
    #expect(model.nowState == .unassigned(.folder("/play/x")))
    #expect(model.todayPlaces == result.places.first?.places && model.todayPlaces?.count == 1)
    #expect(model.todayWithoutClient == result.unassigned.first?.time)
  }

  @Test func aPinShowsUntilItEnds() async throws {
    let today = try StoredToday(.ofWork())
    await today.show()
    #expect(today.model.pin == nil)
    try await today.actions.pin(Pin(clientID: "client-b", projectID: "website"))
    await until { today.model.pin != nil }
    #expect(today.model.pin == Pin(clientID: "client-b", projectID: "website"))
    today.now.value += 1
    try await today.actions.unpin()
    await until { today.model.pin == nil }
    #expect(today.model.pin == nil)
  }

  @Test func aPinShowsInTheLoadOfTheMomentItStartsAndNotInThatOfItsEnd() async {
    var day = InventedDay()
    day.add(.pinStarted(clientID: "client-b", projectID: nil), from: .manual, at: "11:59")
    day.add(.pinEnded, from: .manual, at: "12:00")
    let bench = TodayBench(day)
    let pin = Pin(clientID: "client-b", projectID: nil)
    for (load, (moment, shown)) in [
      (InventedDay.at("11:59") - 1, nil), (InventedDay.at("11:59"), pin), (InventedDay.at("12:00") - 1, pin),
      (InventedDay.at("12:00"), nil),
    ].enumerated() {
      bench.now.value = moment
      bench.model.appeared()
      await bench.untilLoads(load + 1)
      await until { bench.model.input?.now == moment }
      #expect(bench.model.pin == shown)
      bench.model.disappeared()
    }
  }

  @Test func afterARestartOfTheAppNoPinShowsAlthoughNoneEnded() async throws {
    var day = InventedDay.ofWork()
    day.add(.pinStarted(clientID: "client-b", projectID: nil), from: .manual, at: "10:15")
    day.appRuns = [
      AppRun(startedAt: InventedDay.at("08:00"), lastAliveAt: InventedDay.at("11:00"), stoppedAt: nil),
      AppRun(startedAt: InventedDay.at("11:02"), lastAliveAt: InventedDay.at("12:00"), stoppedAt: nil),
    ]
    let today = try StoredToday(day)
    await today.show()
    #expect(today.model.input?.observations.contains { $0.data.kind == .pinStarted } == true)
    #expect(today.model.pin == nil)
  }

  @Test func withAConfigurationThatCouldNotStartTheTotalsAreThoseOfTheStoredVersions() async throws {
    let database = try TrackerDatabase(path: ":memory:")
    try InventedDay.ofWork().store(in: database)
    let config = FakeConfigService()
    config.set { $0.start = { throw SampleError("the folder cannot be written") } }
    let running = RunningApp(
      services: .sample(HealthBench(), config: config, calculation: CalculationLoader(database: database)),
      now: { InventedDay.at("12:00") })
    await running.configStart.start()
    #expect(running.configStart.failure != nil)
    running.today.appeared()
    await until { running.today.totals != nil }
    #expect(running.today.totals?.map(\.clientID) == ["client-a"])
    #expect(running.today.totals?.first?.attentionHours == 1)
    running.today.disappeared()
  }

  @Test func timeOfAnotherDayInTheRangeIsNotOfToday() async {
    let result = Calculation.run(InventedDay.ofWork().input())
    var day = InventedDay()
    day.add(.timezoneChanged(identifier: "Pacific/Kiritimati"), from: .presence, at: "11:59")
    let model = TodayModel(
      calculation: FakeLoader(day), now: { InventedDay.at("12:00") }, time: LocalTime(timeZone: .gmt),
      run: { _ in result })
    model.appeared()
    await until { model.input != nil }
    #expect(!result.lines.isEmpty && model.totals == [])
    #expect(!result.places.isEmpty && model.todayPlaces == [])
    #expect(model.todayWithoutClient == UnassignedTime(attentionSeconds: 0, agentSeconds: 0))
  }
}
