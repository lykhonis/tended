import TrackerCore
import TrackerStore

@testable import TrackerApp

@MainActor struct DayBench {
  let loader: FakeLoader
  let corrections: FakeCorrections
  let snapshots = FakeSnapshots()
  let config = FakeConfigService()
  let now = SharedValue(InventedDay.at("12:00"))
  let loadsThatEnded = SharedValue(0)
  let model: DayModel

  init(_ day: InventedDay = .ofWork()) {
    loader = FakeLoader(day)
    corrections = FakeCorrections(day.corrections, config: day.input().config)
    model = DayModel(
      calculation: loader, snapshots: snapshots,
      actions: Actions(corrections: corrections, observations: FakeStore(), now: { [now] in now.value }),
      config: config, now: { [now] in now.value }, time: LocalTime(timeZone: .gmt),
      wait: { [loadsThatEnded] _ in loadsThatEnded.update { $0 += 1 } })
  }

  func show() async {
    model.appeared()
    await until { model.content != nil }
  }
}

@MainActor struct StoredDay {
  let database: TrackerDatabase
  let now = SharedValue(InventedDay.at("12:00"))
  let model: DayModel

  init(_ day: InventedDay = .ofWork(), now moment: Int64 = InventedDay.at("12:00")) throws {
    now.value = moment
    database = try TrackerDatabase(path: ":memory:")
    try day.store(in: database)
    model = DayModel(
      calculation: CalculationLoader(database: database), snapshots: SnapshotStore(database: database),
      actions: Actions(
        corrections: CorrectionStore(database: database), observations: ObservationStore(database: database),
        now: { [now] in now.value }), config: FakeConfigService(), now: { [now] in now.value },
      time: LocalTime(timeZone: .gmt), wait: { _ in })
  }

  func show() async {
    model.appeared()
    await until { model.content != nil }
  }

  func stored() throws -> [Correction] { try CorrectionStore(database: database).corrections() }
}

extension DayModel {
  func client(_ id: String) -> LaneGroup? { content?.clients.first { $0.owner == .client(id) } }

  func target(_ clientID: String, project: String? = nil) -> AssignTarget? {
    content?.targets.first { $0.clientID == clientID && $0.projectID == project }
  }

  func untilAssigned(_ session: String, to target: AssignTarget) async {
    await assign(.session(session), to: target)
    await until { effect.state.effect != nil }
    await assignShown()
  }
}

extension InventedDay {
  static let wholeMorning = TimeRange(start: at("09:00"), end: at("10:00"))

  static func ofManyFolders(_ count: Int) -> InventedDay {
    var day = InventedDay()
    for number in 0..<count {
      let session = "ses-\(number)"
      day.seen(session, in: "/play/folder-\(number)")
      let start = 540 + number * 3
      let clock = { (minute: Int) in "\(minute / 60):\(minute % 60)" }
      day.agent(session, from: clock(start), until: clock(start + 2))
    }
    return day
  }

  static func ofASharedFolder() -> (day: InventedDay, config: ConfigHistory) {
    let day = InventedDay.ofWork()
    let document = document(day.clients).replacing(sharedFolders: [ConfigSharedFolder(path: "/play/tools")])
    return (day, history(of: document))
  }

  static func history(of document: ConfigDocument) -> ConfigHistory {
    ConfigHistory(versions: [
      ConfigVersion(
        version: 1, document: document, origin: .file, acceptedAt: 1, appliesFrom: "2026-01-01", undone: false)
    ])
  }

  func input(under config: ConfigHistory, range: TimeRange = Self.range) -> CalculationInput {
    let input = input(range: range)
    return CalculationInput(
      observations: input.observations, imports: input.imports, appRuns: input.appRuns,
      corrections: input.corrections, config: config, range: input.range, now: input.now)
  }
}
