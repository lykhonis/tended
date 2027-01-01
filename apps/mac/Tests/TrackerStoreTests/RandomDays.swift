import Foundation
import TrackerCore
import TrackerTestSupport

/// Three invented days with little in them, so that most of what a short range needs lies outside it, or two hours with
/// much in them, so that what lies near it matters too. Everything happens at the start of a slot, much of it in the
/// same one.
struct RandomDays {
  private static let slot: Int64 = 30_000
  private static let start: Int64 = 1_767_571_200_000
  private static let week = 20_160

  /// `ses-unseen` is known only as a parent, and `ses-bare` has no facts at all.
  private static let sessions = [
    (id: "ses-a", folder: "/work/a", parent: nil), (id: "ses-a-child", folder: "/work/b", parent: "ses-a"),
    (id: "ses-a-grandchild", folder: "/elsewhere", parent: "ses-a-child"),
    (id: "ses-site", folder: "/work/a/site", parent: nil), (id: "ses-b", folder: "/work/b", parent: nil),
    (id: "ses-b-child", folder: "/work/b", parent: "ses-b"),
    (id: "ses-orphan", folder: "/work/b", parent: "ses-unseen"),
    (id: "ses-sibling", folder: "/work/a", parent: "ses-unseen"), (id: "ses-x", folder: "/elsewhere", parent: nil),
    (id: "ses-play", folder: "/work/a/play", parent: nil), (id: "ses-bare", folder: nil, parent: nil),
  ]

  private var generator: SeededGenerator
  private var made = 0
  private var day = StoredDay()
  private var slots = 8640
  /// With little else than what counts long after it happened.
  private var isQuiet = false
  /// When that happened.
  private var lasting: [Int64] = []

  init(seed: UInt64) {
    generator = SeededGenerator(seed: seed)
  }

  // MARK: What is asked for

  /// Around something that happened, or where something from before the margin still counts, from half a minute to a
  /// day.
  mutating func range(of day: StoredDay) -> TimeRange {
    let work = day.observations.filter { [.runStarted, .runAlive, .inputMinute].contains($0.data.kind) }
    let margin = Int64(Calculation.marginSeconds(config: ConfigHistory(versions: day.versions))) * 1000
    let (around, slots) = [
      (day.observations.map(\.at), -60...60), (work.map(\.at), -10...4),
      (lasting.map { $0 + margin }, 0...(chance(70) ? 20 : 400)),
    ][isQuiet && chance(80) ? 2 : integer(0...2)]
    let near = around.randomElement(using: &generator) ?? Self.start
    let start = later(near, slots)
    let length = chance(60) ? integer(1...40) : integer(1...2880)
    return TimeRange(start: start, end: start + Int64(length) * Self.slot)
  }

  mutating func storedDay() -> StoredDay {
    day = StoredDay()
    let isDense = chance(40)
    isQuiet = chance(35)
    slots = isDense ? 240 : 8640
    makeImports()
    for session in Self.sessions { see(session.id, folder: session.folder, parent: session.parent) }
    for _ in 0..<(isQuiet ? integer(0...1) : integer(4...20)) { work() }
    for _ in 0..<(isQuiet ? 0 : integer(0...5)) { longRun() }
    for _ in 0..<(isQuiet ? 0 : integer(0...6)) { sitting() }
    for _ in 0..<(isQuiet ? integer(1...2) : integer(0...6)) { leave() }
    for _ in 0..<(isQuiet ? 0 : integer(0...(isDense ? 3 : 16))) { change() }
    for _ in 0..<(isQuiet ? 0 : integer(0...(isDense ? 1 : 4))) { sleep() }
    if chance(50) { add(.timezoneChanged(identifier: ["Asia/Tokyo", "Europe/Berlin"][integer(0...1)]), at: moment()) }
    makeAppRuns()
    makeCorrections()
    makeVersions()
    day.now = isQuiet || chance(50) ? Self.start + Int64(slots) * Self.slot : moment()
    if chance(30) { stillGoingOn() }
    makeWindows()
    return day
  }

  // MARK: Numbers

  private mutating func integer(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &generator) }
  private mutating func chance(_ percent: Int) -> Bool { integer(0...99) < percent }
  private mutating func moment() -> Int64 { Self.start + Int64(integer(0...(slots - 1))) * Self.slot }
  private mutating func later(_ moment: Int64, _ slots: ClosedRange<Int>) -> Int64 {
    moment + Int64(integer(slots)) * Self.slot
  }
  private mutating func session() -> String { Self.sessions[integer(0...(Self.sessions.count - 1))].id }

  /// The identifiers do not follow the order of the times.
  private mutating func add(
    _ data: ObservationData, from source: ObservationSource? = nil, _ session: String? = nil, at moment: Int64
  ) {
    made += 1
    day.observations.append(
      Observation(
        id: "id-\(integer(0...9))-\(made)", source: source ?? data.kind.usualSource, at: moment, sessionID: session,
        data: data))
  }

  // MARK: Sessions and runs

  private mutating func see(_ session: String, folder: String?, parent: String?) {
    guard folder != nil else { return }
    let first = chance(70) ? Self.start + Int64(integer(0...600)) * Self.slot : later(moment(), 0...Self.week)
    add(.sessionSeen(SessionFacts(directory: folder, parentID: parent)), session, at: first)
    for _ in 0..<integer(0...2) {
      let facts =
        switch integer(0...3) {
        case 0: SessionFacts(title: "Title \(integer(1...9)) of \(session)")
        case 1: SessionFacts(directory: ["/work/a", "/work/b", "/elsewhere"][integer(0...2)])
        case 2: SessionFacts(createdAt: later(first, -200...0))
        default: SessionFacts(directory: folder, parentID: parent, title: "Work in \(session)")
        }
      add(.sessionSeen(facts), session, at: later(moment(), 0...(chance(30) ? Self.week : 0)))
    }
    if chance(10) { add(.sessionRemoved, session, at: moment()) }
  }

  /// From the plugin, from an import, or from both, with a part of it missing now and then.
  private mutating func sources(_ session: String) -> [ObservationSource] {
    let isImported = day.imports.contains { $0.sessionIDs.contains(session) }
    guard isImported else { return [.server] }
    return [[.server], [.historyImport], [.server, .historyImport]][integer(0...2)]
  }

  private mutating func work() {
    let session = session()
    let sources = sources(session)
    let window = chance(50) ? "win-\(integer(1...3))" : nil
    var at = moment()
    for _ in 0..<integer(1...3) {
      if chance(60) { add(.inputMinute(lastInputAt: at + 15_000), at: at - at % 60_000) }
      if let window { add(.viewChanged(instanceID: window, focus: .focused), session, at: at) }
      let isAutomation = chance(15)
      for source in sources where chance(85) {
        add(.promptSent(messageID: "msg", automation: isAutomation), from: source, session, at: at)
      }
      at = later(at, 0...1)
      for source in sources where chance(90) { add(.runStarted, from: source, session, at: at) }
      let request = "req-\(integer(0...3))"
      for _ in 0..<integer(0...6) {
        at = later(at, 1...4)
        if chance(70) { add(.runAlive, session, at: at) }
        if let window, chance(70) { add(.viewAlive(instanceID: window), session, at: at) }
        if chance(20) { add(.ownerAsked(requestID: request, type: .form), session, at: at) }
        if chance(20) { add(.ownerAnswered(requestID: request, type: .form), session, at: at) }
        if chance(20) { add(.responseFinished(outputTokens: integer(0...5) * 1000), session, at: at) }
      }
      for source in sources where chance(85) { add(.runEnded(outcome: .unknown), from: source, session, at: at) }
      if chance(30) { add(.resultViewed(finishedAt: at), session, at: later(at, 0...10)) }
      at = later(at, 0...60)
    }
  }

  /// Hours without a sign of life, as an import gives it, with waits of a session below it now and then.
  private mutating func longRun() {
    let session = session()
    let source = sources(session).last ?? .server
    let from = moment()
    let until = later(from, 100...4000)
    add(.promptSent(messageID: "msg", automation: false), from: source, session, at: from)
    add(.runStarted, from: source, session, at: from)
    if chance(85) { add(.runEnded(outcome: .succeeded), from: source, session, at: until) }
    if chance(40) {
      let asked = later(from, 0...3000)
      let request = "long-\(made)"
      let waiting = chance(50) ? session : self.session()
      add(.ownerAsked(requestID: request, type: .permission), waiting, at: asked)
      if chance(80) {
        add(.ownerAnswered(requestID: request, type: .permission), waiting, at: later(asked, 0...2000))
      }
    }
  }

  /// A run, and the owner at the Mac, at the very end.
  private mutating func stillGoingOn() {
    let session = session()
    add(.runStarted, session, at: day.now - Int64(integer(3...30)) * Self.slot)
    add(.runAlive, session, at: day.now - Int64(integer(0...6)) * Self.slot)
    add(.inputMinute(lastInputAt: day.now - 15_000), at: day.now - 60_000)
  }

  // MARK: The owner

  /// Some minutes at the Mac with a terminal.
  private mutating func sitting() {
    var at = moment()
    let window = "win-\(integer(1...3))"
    for _ in 0..<integer(3...30) {
      if chance(80) { add(.inputMinute(lastInputAt: at + Int64(integer(0...1)) * 29_000), at: at - at % 60_000) }
      let session = chance(85) ? session() : nil
      switch integer(0...9) {
      case 0: add(.viewChanged(instanceID: window, focus: .focused), session, at: at)
      case 1: add(.viewChanged(instanceID: window, focus: chance(50) ? .notFocused : .unknown), session, at: at)
      case 2: add(.viewClosed(instanceID: window), at: at)
      case 3...7: add(.viewAlive(instanceID: window), session, at: at)
      default: break
      }
      at = later(at, 1...6)
    }
  }

  /// The owner prompts, a terminal says that it lost the focus, mostly after that, and is silent from then on. Input
  /// goes on.
  private mutating func leave() {
    let session = ["ses-a", "ses-b", "ses-site"][integer(0...2)]
    let prompted = moment()
    add(.promptSent(messageID: "msg", automation: false), session, at: prompted)
    add(.runStarted, session, at: prompted)
    add(.runEnded(outcome: .succeeded), session, at: later(prompted, 40...240))
    lasting.append(prompted)
    for minute in 0..<Int64(integer(10...60)) {
      let at = prompted - prompted % 60_000 + minute * 60_000
      add(.inputMinute(lastInputAt: at + 15_000), at: at)
    }
    let window = "gone-\(made)"
    let lost = later(prompted, -1...(chance(60) ? 4 : 20))
    if chance(40) { add(.viewChanged(instanceID: window, focus: .focused), self.session(), at: later(lost, -3...0)) }
    switch integer(0...2) {
    case 0: add(.viewClosed(instanceID: window), at: lost)
    case 1: add(.viewChanged(instanceID: window, focus: chance(50) ? .notFocused : .unknown), at: lost)
    default: add(.viewChanged(instanceID: window, focus: .notFocused), self.session(), at: lost)
    }
    if chance(20) { add(.viewAlive(instanceID: window), session, at: later(lost, 1...60)) }
  }

  private mutating func change() {
    let changes: [ObservationData] = [
      .pinStarted(clientID: "client-a", projectID: nil), .pinStarted(clientID: "client-b", projectID: "app"),
      .pinStarted(clientID: "client-c", projectID: nil), .pinEnded, .screenLocked, .screenLocked, .screenUnlocked,
      .screenUnlocked,
    ]
    add(changes[integer(0...(changes.count - 1))], at: moment())
  }

  /// Often without its wake, and now and then with an unlock before it.
  private mutating func sleep() {
    let from = moment()
    add(.systemSlept, at: from)
    let until = later(from, 1...600)
    if chance(30) { add(.screenUnlocked, at: later(from, 1...100)) }
    if chance(60) { add(.systemWoke, at: until) }
  }

  /// All the time, or with stops, crashes and restarts.
  private mutating func makeAppRuns() {
    if chance(isQuiet ? 70 : 50) {
      let end = Self.start + Int64(slots) * Self.slot
      day.appRuns = [AppRun(startedAt: Self.start, lastAliveAt: end, stoppedAt: nil)]
      return
    }
    if chance(isQuiet ? 90 : 20) {
      // Two copies of the app ran at once, and a pin started in both.
      let (first, second) = (moment(), later(Self.start, 0...slots))
      let both = max(first, second)
      let last = later(both, 1000...8000)
      day.appRuns = [
        AppRun(startedAt: first, lastAliveAt: later(both, 2...60), stoppedAt: nil),
        AppRun(startedAt: second, lastAliveAt: last, stoppedAt: last),
      ]
      if chance(40) {
        add(.screenLocked, at: later(second, 0...20))
        add(.screenLocked, at: later(both, 0...10))
        lasting.append(both)
        return
      }
      let pinned = later(both, 0...10)
      add(.pinStarted(clientID: "client-b", projectID: nil), at: pinned)
      lasting.append(pinned)
      return
    }
    var start = chance(60) ? Self.start : moment()
    day.appRuns = (0..<integer(0...5)).map { _ in
      let end = later(start, 1...3000)
      defer { start = later(end, 0...200) }
      return AppRun(startedAt: start, lastAliveAt: end, stoppedAt: chance(50) ? end : nil)
    }
  }

  private static let windows: [WindowFront] = [
    window("com.example.editor", document: "/work/a/notes.txt"), window("com.example.editor"),
    window("com.example.chat"), window("com.example.browser", address: "https://bank.example/account"),
    window("com.example.browser", address: "https://www.bank.example/"), window("com.example.browser"),
    .shown(
      ShownWindow(
        app: "com.example.browser.app.abcdef", appName: "Bank", title: nil, document: nil, documentKind: nil,
        address: nil, webApp: WebAppOrigin(parent: "com.example.browser", host: "bank.example"))),
    .withheld, .none,
  ]

  private static func window(_ app: String, document: String? = nil, address: String? = nil) -> WindowFront {
    .shown(
      ShownWindow(
        app: app, appName: nil, title: "Title", document: document, documentKind: document == nil ? nil : .file,
        address: address.flatMap(WebAddress.stored(from:)), webApp: nil))
  }

  private mutating func makeWindows() {
    guard chance(60) else { return }
    for _ in 0..<integer(1...12) {
      add(.windowFront(Self.windows[integer(0...(Self.windows.count - 1))]), at: moment())
    }
  }

  // MARK: What the owner decided

  private mutating func makeImports() {
    guard chance(50) else { return }
    day.imports = (0..<integer(1...2)).map { _ in
      let start = moment()
      let named = Self.sessions.map(\.id).filter { _ in chance(40) }
      return ImportRecord(range: TimeRange(start: start, end: later(start, 10...4000)), sessionIDs: Set(named))
    }
  }

  private mutating func makeCorrections() {
    guard chance(40) else { return }
    day.corrections = (0..<integer(1...4)).map { number in
      let start = moment()
      let isAssign = chance(65)
      let form = integer(0...3)
      return Correction(
        id: "cor-\(integer(0...9))-\(number)", kind: isAssign ? .assign : .exclude,
        sessionID: form == 0 ? nil : session(), startAt: form == 3 ? nil : start,
        endAt: form == 3 ? nil : later(start, 1...2000),
        clientID: isAssign ? "client-\(["a", "b", "c"][number % 3])" : nil, projectID: nil,
        createdAt: Int64(integer(1...3)), revertedAt: chance(15) ? 9 : nil)
    }
    // In the order in which the store gives them.
    day.corrections.sort { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
  }

  private static let capture = CaptureSettings(
    windows: true, chromeTabs: true, excludedApps: ["com.example.chat"], excludedSites: ["bank.example"])

  private mutating func makeVersions() {
    day.versions = (0..<integer(0...3)).map { number in
      ConfigVersion(
        version: number + 1, document: document(capture: number.isMultiple(of: 2) ? .defaults : Self.capture),
        origin: .file, acceptedAt: Int64(number),
        appliesFrom: ["2026-01-01", "2026-01-06", "2026-01-07", "2026-01-08"][integer(0...3)], undone: chance(15))
    }
  }

  private mutating func document(capture: CaptureSettings) -> ConfigDocument {
    let folders = [
      "client-a": [
        ConfigFolder(path: "/work/a", projectID: nil), ConfigFolder(path: "/work/a/site", projectID: "app"),
      ],
      "client-b": [ConfigFolder(path: "/work/b", projectID: nil)], "client-c": [],
    ]
    let apps = [
      "client-a": [ConfigApp(bundleID: "com.example.editor", projectID: nil)],
      "client-b": [ConfigApp(bundleID: "com.example.chat", projectID: nil)],
    ]
    let clients = ["client-a", "client-b", "client-c"].map { id in
      ConfigClient(
        id: id, name: id, archived: false, terms: terms(),
        projects: [ConfigProject(id: "app", name: "App", archived: false)], folders: folders[id] ?? [],
        sites: [], apps: apps[id] ?? [])
    }
    return ConfigDocument(
      settings: GlobalSettings(
        idleAfterSeconds: integer(4...12) * 30, attendedWaitLimitSeconds: integer(0...40) * 30,
        readingSecondsPer1000Tokens: integer(0...12) * 30, readingLimitSeconds: integer(0...(chance(50) ? 8 : 40)) * 30,
        agentRunLimitSeconds: [1800, 7200, 86_400][integer(0...2)], roundingStepMinutes: 6, roundingMode: .nearest),
      clients: clients, ignoredFolders: ["/work/a/play"], sharedFolders: [],
      ignoredSites: [], ignoredApps: [], capture: capture)
  }

  private mutating func terms() -> BillingTerms {
    BillingTerms(
      rate: chance(80) ? Rate(perHour: Decimal(integer(1...9_999_999)) / 10_000, currency: "EUR") : nil,
      agentBilled: chance(85), agentRate: nil, agentGrouping: .separate, attendedWaitBilled: chance(85),
      attendedWaitLimitSeconds: chance(40) ? integer(0...60) * 30 : nil, roundingStepMinutes: nil, roundingMode: nil)
  }
}

extension ObservationKind {
  fileprivate var usualSource: ObservationSource {
    switch self {
    case .viewChanged, .viewAlive, .viewClosed: .terminal
    case .windowFront: .window
    case .inputMinute, .screenLocked, .screenUnlocked, .systemSlept, .systemWoke, .timezoneChanged: .presence
    case .pinStarted, .pinEnded: .manual
    default: .server
    }
  }
}
