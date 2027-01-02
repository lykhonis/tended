import Foundation
import Testing
import TrackerCore
import TrackerStore

/// What lies outside the range and still decides what is in it, one case at a time. The range is in 7 January, and the
/// times are in GMT.
@Suite struct LoadedCaseTests {
  private var day = StoredDay()
  private var made = 0

  init() {
    day.versions = [version(1, folder: "/work/a", client: "client-a", from: "2026-01-01")]
    day.appRuns = [AppRun(startedAt: time(1, "00:00"), lastAliveAt: time(20, "00:00"), stoppedAt: time(20, "00:00"))]
    day.now = time(20, "00:00")
  }

  // MARK: Helpers

  private func time(_ date: Int64, _ clock: String) -> Int64 {
    let minutes = clock.split(separator: ":").reduce(Int64(0)) { $0 * 60 + (Int64($1) ?? 0) }
    return 1_767_225_600_000 + ((date - 1) * 1440 + minutes) * 60_000
  }

  private func version(_ number: Int, folder: String, client: String, from day: LocalDay) -> ConfigVersion {
    let owner = ConfigClient(
      id: client, name: client, archived: false, terms: .defaults, projects: [],
      folders: [ConfigFolder(path: folder, projectID: nil)], sites: [], apps: [])
    return ConfigVersion(
      version: number,
      document: ConfigDocument(
        settings: .defaults, clients: [owner], ignoredFolders: [], sharedFolders: [],
        ignoredSites: [], ignoredApps: [], capture: .defaults),
      origin: .file, acceptedAt: 1, appliesFrom: day, undone: false)
  }

  private mutating func add(
    _ data: ObservationData, _ session: String? = nil, _ date: Int64, _ clock: String,
    from source: ObservationSource = .server
  ) {
    made += 1
    day.observations.append(
      Observation(id: "id-\(1000 + made)", source: source, at: time(date, clock), sessionID: session, data: data))
  }

  private mutating func seen(
    _ session: String, folder: String? = nil, parent: String? = nil, _ date: Int64, _ clock: String
  ) {
    add(.sessionSeen(SessionFacts(directory: folder, parentID: parent, title: "Title")), session, date, clock)
  }

  private mutating func prompt(_ session: String, _ date: Int64, _ clock: String) {
    add(.promptSent(messageID: "msg", automation: false), session, date, clock)
  }

  private mutating func input(_ clocks: String...) {
    for clock in clocks { add(.inputMinute(lastInputAt: time(7, clock)), nil, 7, clock, from: .presence) }
  }

  /// A sleep and a lock after the range that the look at what the owner is on now loads. What comes before them has to be
  /// loaded for the range itself.
  private mutating func laterSleepAndLock() {
    add(.systemSlept, nil, 15, "10:00", from: .presence)
    add(.systemWoke, nil, 15, "11:00", from: .presence)
    add(.screenLocked, nil, 15, "12:00", from: .presence)
    add(.screenUnlocked, nil, 15, "13:00", from: .presence)
  }

  /// What the loaded part gives. It is checked against everything stored.
  private func result(_ from: String, _ until: String, config: ConfigHistory? = nil) throws -> CalculationResult {
    let range = TimeRange(start: time(7, from), end: time(7, until))
    let loaded = Calculation.run(try day.loader().calculationInput(range: range, now: day.now, config: config))
    #expect(loaded == Calculation.run(day.everything(range, config: config)))
    return loaded
  }

  private func unassignedAttention(_ from: String, _ until: String, config: ConfigHistory? = nil) throws -> Int {
    UnassignedTime.total(try result(from, until, config: config).unassigned).attentionSeconds
  }

  private let clientA = Target.client(clientID: "client-a", projectID: nil)
  private let clientB = Target.client(clientID: "client-b", projectID: nil)

  // MARK: After the range

  @Test mutating func aSessionSeenOnlyAWeekLaterKeepsItsFolderAndItsParent() throws {
    seen("ses-top", folder: "/work/a/deep", 14, "10:00")
    seen("ses-child", folder: "/elsewhere", parent: "ses-top", 14, "10:01")
    add(.runStarted, "ses-child", 7, "10:00")
    add(.runEnded(outcome: .succeeded), "ses-child", 7, "10:30")
    let result = try result("09:00", "11:00")
    #expect(result.agentRuns.map(\.target) == [clientA])
    #expect(result.sessions.map(\.topLevelID) == ["ses-top", "ses-top"])
    #expect(result.sessions.first { $0.id == "ses-child" }?.folders.map(\.directory) == ["/elsewhere"])
  }

  /// 23:00 to 01:00 the next day, of which one hour lies before midnight.
  @Test mutating func aRunThatEndsTheDayAfterHasItsFullLengthInside() throws {
    seen("ses-a", folder: "/work/a", 7, "22:00")
    add(.runStarted, "ses-a", 7, "23:00")
    add(.runAlive, "ses-a", 7, "23:01")
    add(.runEnded(outcome: .succeeded), "ses-a", 8, "01:00")
    let result = try result("00:00", "24:00")
    #expect(result.agentRuns.map(\.range) == [TimeRange(start: time(7, "23:00"), end: time(8, "00:00"))])
    #expect(result.agentRuns.first?.evidence == ["id-1002", "id-1004"])
  }

  /// Presence to the end of the range depends on the next input: a gap counts up to 180 s.
  @Test(arguments: [("10:06", 300), ("10:15", 240)])
  mutating func theInputAfterTheRangeClosesTheLastGapWhenItIsNear(next: String, seconds: Int) throws {
    input("10:00", "10:02", "10:04", next)
    #expect(try unassignedAttention("10:00", "10:05") == seconds)
  }

  /// Its end was lost, so the last sign of life is what the run names as its end.
  @Test mutating func theSignsOfLifeAfterTheRangeTellHowLongARunWentOn() throws {
    seen("ses-a", folder: "/work/a", 7, "09:00")
    add(.runStarted, "ses-a", 7, "10:00")
    add(.runAlive, "ses-a", 7, "10:01")
    add(.runAlive, "ses-a", 7, "13:00")
    add(.runAlive, "ses-a", 7, "14:00")
    let runs = try result("10:00", "10:30").agentRuns
    #expect(runs.map(\.range) == [TimeRange(start: time(7, "10:00"), end: time(7, "10:30"))])
    #expect(runs.first?.evidence == ["id-1002", "id-1005"])
  }

  /// The live end lies in the import, which has another one.
  @Test mutating func aRunGoesOnToTheEndThatNoImportReplaces() throws {
    seen("ses-a", folder: "/work/a", 7, "09:00")
    add(.runStarted, "ses-a", 7, "10:00")
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "12:00")
    add(.runEnded(outcome: .unknown), "ses-a", 7, "12:30", from: .historyImport)
    day.imports = [
      ImportRecord(range: TimeRange(start: time(7, "11:00"), end: time(8, "00:00")), sessionIDs: ["ses-a"])
    ]
    #expect(try result("10:00", "10:30").agentRuns.first?.evidence == ["id-1002", "id-1004"])
  }

  /// The run that waited ended, and the session still waits for the answer in the next one.
  @Test mutating func aWaitGoesOnToItsAnswerAfterTheRange() throws {
    seen("ses-a", folder: "/work/a", 7, "09:00")
    add(.runStarted, "ses-a", 7, "10:00")
    add(.ownerAsked(requestID: "req", type: .form), "ses-a", 7, "10:10")
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "10:20")
    add(.runStarted, "ses-a", 7, "10:30")
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "10:50")
    add(.ownerAnswered(requestID: "req", type: .form), "ses-a", 8, "10:00")
    #expect(
      try result("10:00", "11:00").agentRuns.map(\.range)
        == [TimeRange(start: time(7, "10:00"), end: time(7, "10:10"))])
  }

  /// The app stopped while the screen was locked, and the unlock was recorded the next day.
  @Test mutating func aLockHoldsAcrossARestartUntilItsUnlockAfterTheRange() throws {
    day.appRuns = [
      AppRun(startedAt: time(7, "08:00"), lastAliveAt: time(7, "09:00"), stoppedAt: time(7, "09:00")),
      AppRun(startedAt: time(7, "10:00"), lastAliveAt: time(9, "00:00"), stoppedAt: time(9, "00:00")),
    ]
    add(.screenLocked, nil, 7, "08:30", from: .presence)
    input("10:10", "10:12", "10:14")
    add(.screenUnlocked, nil, 8, "08:00", from: .presence)
    laterSleepAndLock()
    #expect(try result("10:00", "11:00").attention.isEmpty)
  }

  /// The next lock comes before any unlock, so the unlock of the first one was lost, and it ended with the app.
  @Test mutating func aLockBeforeTheUnlockAfterTheRangeEndsTheFirstWithTheApp() throws {
    day.appRuns = [
      AppRun(startedAt: time(7, "08:00"), lastAliveAt: time(7, "09:00"), stoppedAt: time(7, "09:00")),
      AppRun(startedAt: time(7, "10:00"), lastAliveAt: time(9, "00:00"), stoppedAt: time(9, "00:00")),
    ]
    add(.screenLocked, nil, 7, "08:30", from: .presence)
    input("10:10", "10:12", "10:14")
    add(.screenLocked, nil, 8, "07:00", from: .presence)
    add(.screenUnlocked, nil, 8, "08:00", from: .presence)
    laterSleepAndLock()
    #expect(try unassignedAttention("10:00", "11:00") == 240)
  }

  /// An input was recorded in the sleep, whose wake came after the range.
  @Test mutating func aSleepHoldsUntilItsWakeAfterTheRange() throws {
    seen("ses-a", folder: "/work/a", 7, "09:00")
    add(.runStarted, "ses-a", 7, "10:00")
    add(.runEnded(outcome: .succeeded), "ses-a", 8, "11:00")
    add(.systemSlept, nil, 7, "10:30", from: .presence)
    input("10:31")
    add(.systemWoke, nil, 8, "08:00", from: .presence)
    laterSleepAndLock()
    #expect(
      try result("10:00", "11:00").agentRuns.map(\.range)
        == [TimeRange(start: time(7, "10:00"), end: time(7, "10:30"))])
  }

  /// The next sleep comes before any wake, so the wake of the first was lost, and the input after it ended it.
  @Test mutating func aSleepBeforeTheWakeAfterTheRangeEndsTheFirstAtTheNextInput() throws {
    seen("ses-a", folder: "/work/a", 7, "09:00")
    add(.runStarted, "ses-a", 7, "10:00")
    add(.runEnded(outcome: .succeeded), "ses-a", 8, "11:00")
    add(.systemSlept, nil, 7, "10:30", from: .presence)
    input("10:40")
    add(.systemSlept, nil, 8, "07:00", from: .presence)
    add(.systemWoke, nil, 8, "08:00", from: .presence)
    laterSleepAndLock()
    #expect(
      try result("10:00", "11:00").agentRuns.map(\.range) == [
        TimeRange(start: time(7, "10:00"), end: time(7, "10:30")),
        TimeRange(start: time(7, "10:40"), end: time(7, "11:00")),
      ])
  }

  /// `ses-top` has a prompt only the day after. Its first turn, which the subagent belongs to, starts there.
  @Test mutating func theFirstObservationOfASessionCountsWhereverItLies() throws {
    day.versions.append(version(2, folder: "/work/a", client: "client-b", from: "2026-01-08"))
    seen("ses-child", folder: "/elsewhere", parent: "ses-top", 7, "10:00")
    add(.runStarted, "ses-child", 7, "10:00")
    add(.runEnded(outcome: .succeeded), "ses-child", 7, "10:30")
    prompt("ses-top", 8, "10:00")
    seen("ses-top", folder: "/work/a", 9, "10:00")
    #expect(try result("09:00", "11:00").agentRuns.map(\.target) == [clientB])
  }

  /// The import replaces the prompt of 8 January by one of the day after, which is then where the first turn starts.
  @Test mutating func theFirstObservationIsOneThatNoImportReplaces() throws {
    day.versions.append(version(2, folder: "/work/a", client: "client-b", from: "2026-01-09"))
    day.versions.append(version(3, folder: "/work/a", client: "client-c", from: "2026-01-10"))
    seen("ses-child", folder: "/elsewhere", parent: "ses-top", 7, "10:00")
    add(.runStarted, "ses-child", 7, "10:00")
    add(.runEnded(outcome: .succeeded), "ses-child", 7, "10:30")
    prompt("ses-top", 8, "10:00")
    add(.promptSent(messageID: "msg", automation: false), "ses-top", 9, "10:00", from: .historyImport)
    seen("ses-top", folder: "/work/a", 10, "10:00")
    day.imports = [
      ImportRecord(range: TimeRange(start: time(8, "00:00"), end: time(9, "12:00")), sessionIDs: ["ses-top"])
    ]
    #expect(try result("09:00", "11:00").agentRuns.map(\.target) == [clientB])
  }

  /// It decides nothing, and is part of what is known of the session.
  @Test mutating func theRemovalOfASessionIsLoaded() throws {
    seen("ses-a", folder: "/work/a", 7, "10:00")
    add(.sessionRemoved, "ses-a", 14, "10:00")
    _ = try result("09:00", "11:00")
    let range = TimeRange(start: time(7, "09:00"), end: time(7, "11:00"))
    let input = try day.loader().calculationInput(range: range, now: day.now, config: nil)
    #expect(input.observations.map(\.id) == ["id-1001", "id-1002"])
  }

  // MARK: Terminals before the window

  private static let losses: [(String, ObservationData, String?)] = [
    ("closed", .viewClosed(instanceID: "win"), nil),
    ("without a session", .viewChanged(instanceID: "win", focus: .notFocused), nil),
    ("unknown", .viewChanged(instanceID: "win", focus: .unknown), nil),
    ("on a session with nothing near", .viewChanged(instanceID: "win", focus: .notFocused), "ses-other"),
  ]

  /// The prompt has to lie before the loaded window, which starts at 09:41.
  private mutating func promptAndSessionInFrontAgain() {
    seen("ses-a", folder: "/work/a", 1, "10:00")
    prompt("ses-a", 7, "09:39")
    add(.runStarted, "ses-a", 7, "09:39")
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "10:44")
    for minute in Array(579...597) + Array(630..<660) { input("00:\(minute)") }
    for minute in 600...615 { add(.viewAlive(instanceID: "later"), "ses-a", 7, "00:\(minute)", from: .terminal) }
  }

  @Test mutating func withoutALossOfFocusTheSessionIsWaitedFor() throws {
    promptAndSessionInFrontAgain()
    let wait = try result("10:00", "11:00").attention.filter { $0.kind == .attendedWait }
    #expect(wait.map(\.range.end).max() == time(7, "10:12"))
  }

  /// A loss of focus has no end, so it takes the prompt before it out of front however silent the terminal is.
  @Test(arguments: losses.map(\.0))
  mutating func aLossOfFocusBeforeTheWindowEndsThePromptBeforeIt(name: String) throws {
    let loss = try #require(Self.losses.first { $0.0 == name })
    promptAndSessionInFrontAgain()
    add(loss.1, loss.2, 7, "09:40", from: .terminal)
    let result = try result("10:00", "11:00")
    #expect(Set(result.attention.map(\.kind)) == [.elsewhere])
  }

  @Test mutating func anotherTerminalThatGainsAndLosesTheFocusEndsThePromptBeforeIt() throws {
    promptAndSessionInFrontAgain()
    add(.viewChanged(instanceID: "other", focus: .focused), "ses-other", 7, "09:40", from: .terminal)
    add(.viewClosed(instanceID: "other"), nil, 7, "09:40", from: .terminal)
    #expect(Set(try result("10:00", "11:00").attention.map(\.kind)) == [.elsewhere])
  }

  @Test mutating func aLossOfFocusEndsWhenTheTerminalSpeaksAgain() throws {
    promptAndSessionInFrontAgain()
    add(.viewChanged(instanceID: "win", focus: .notFocused), nil, 7, "09:39", from: .terminal)
    add(.viewAlive(instanceID: "win"), "ses-other", 7, "09:40", from: .terminal)
    let wait = try result("10:00", "11:00").attention.filter { $0.kind == .attendedWait }
    #expect(wait.map(\.range.end).max() == time(7, "10:12"))
  }

  /// The wait after an earlier prompt would end before the range.
  @Test mutating func aLossOfFocusCountsAsFarBackAsAnActionReaches() throws {
    seen("ses-a", folder: "/work/a", 1, "10:00")
    prompt("ses-a", 7, "09:28")
    add(.runStarted, "ses-a", 7, "09:28")
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "10:44")
    for clock in ["09:28", "09:30", "09:32", "09:34", "09:36", "09:38", "09:40", "09:42", "09:44", "09:46"] {
      input(clock)
    }
    add(.viewAlive(instanceID: "later"), "ses-a", 7, "10:00", from: .terminal)
    #expect(try result("10:00", "11:00").attention.map(\.kind) == [.attendedWait])
    add(.viewClosed(instanceID: "win"), nil, 7, "09:29", from: .terminal)
    #expect(try result("10:00", "11:00").attention.isEmpty)
  }

  // MARK: Running times that overlap

  /// The first running time is over before anything of the range, and ended what was on in it.
  private mutating func twoRunningTimesThatOverlap() {
    day.appRuns = [
      AppRun(startedAt: time(7, "00:00"), lastAliveAt: time(7, "02:00"), stoppedAt: time(7, "02:00")),
      AppRun(startedAt: time(7, "01:30"), lastAliveAt: time(7, "15:00"), stoppedAt: time(7, "15:00")),
    ]
  }

  @Test mutating func aPinEndsWithTheFirstOfTwoRunningTimes() throws {
    twoRunningTimesThatOverlap()
    add(.pinStarted(clientID: "client-b", projectID: nil), nil, 7, "01:40", from: .manual)
    prompt("ses-a", 7, "10:00")
    seen("ses-a", folder: "/work/a", 14, "10:00")
    #expect(try result("10:00", "11:00").attention.allSatisfy { $0.target != clientB })
  }

  /// Its unlock was lost.
  @Test mutating func aLockEndsWithTheFirstOfTwoRunningTimes() throws {
    twoRunningTimesThatOverlap()
    add(.screenLocked, nil, 7, "01:40", from: .presence)
    input("10:10", "10:12", "10:14")
    #expect(try unassignedAttention("10:00", "11:00") == 240)
  }

  /// Neither was unlocked, and the first one ends later than the second, with a running time of its own.
  @Test mutating func anEarlierLockCanBeOnLongerThanTheLast() throws {
    day.appRuns = [
      AppRun(startedAt: time(7, "00:00"), lastAliveAt: time(7, "16:40"), stoppedAt: time(7, "16:40")),
      AppRun(startedAt: time(7, "00:50"), lastAliveAt: time(7, "01:40"), stoppedAt: time(7, "01:40")),
    ]
    add(.screenLocked, nil, 7, "00:10", from: .presence)
    add(.screenLocked, nil, 7, "01:00", from: .presence)
    for minute in 595...700 { input("00:\(minute)") }
    #expect(try result("10:00", "11:00").attention.isEmpty)
  }

  // MARK: Before the range

  @Test mutating func anImportedRunAcrossTheWholeRangeIsLoaded() throws {
    seen("ses-a", folder: "/work/a", 14, "10:00")
    add(.runStarted, "ses-a", 7, "09:00", from: .historyImport)
    add(.runEnded(outcome: .unknown), "ses-a", 7, "10:59", from: .historyImport)
    day.imports = [
      ImportRecord(range: TimeRange(start: time(7, "00:00"), end: time(8, "00:00")), sessionIDs: ["ses-a"])
    ]
    #expect(
      try result("10:00", "10:20").agentRuns.map(\.range)
        == [TimeRange(start: time(7, "10:00"), end: time(7, "10:20"))])
  }

  /// Nothing was recorded near the range, and the end of the run before says nothing of this one.
  @Test mutating func aRunAcrossTheRangeIsLoadedAfterOneThatEnded() throws {
    seen("ses-a", folder: "/work/a", 1, "10:00")
    add(.runStarted, "ses-a", 7, "05:00")
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "05:30")
    add(.runStarted, "ses-a", 7, "09:00")
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "15:00")
    #expect(
      try result("10:00", "10:20").agentRuns.map(\.range)
        == [TimeRange(start: time(7, "10:00"), end: time(7, "10:20"))])
  }

  /// The live end lies in the import, which has the run going on. So the live end does not count.
  @Test mutating func aRunWhoseLiveEndAnImportReplacesIsLoaded() throws {
    seen("ses-a", folder: "/work/a", 1, "10:00")
    add(.runStarted, "ses-a", 7, "09:00")
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "09:20")
    add(.runEnded(outcome: .unknown), "ses-a", 7, "10:59", from: .historyImport)
    day.imports = [
      ImportRecord(range: TimeRange(start: time(7, "09:10"), end: time(8, "00:00")), sessionIDs: ["ses-a"])
    ]
    #expect(
      try result("10:00", "10:20").agentRuns.map(\.range)
        == [TimeRange(start: time(7, "10:00"), end: time(7, "10:20"))])
  }

  private static let editor = WindowFront.shown(
    ShownWindow(
      app: "com.example.editor", appName: nil, title: "Title", document: nil, documentKind: nil, address: nil,
      webApp: nil))

  private mutating func front(_ date: Int64, _ clock: String, _ window: WindowFront = editor) {
    add(.windowFront(window), nil, date, clock, from: .window)
  }

  private func loadedFronts(_ from: String, _ until: String) throws -> [String] {
    let range = TimeRange(start: time(7, from), end: time(7, until))
    let input = try day.loader().calculationInput(range: range, now: day.now, config: nil)
    return input.observations.filter { $0.data.kind == .windowFront }.map(\.id)
  }

  @Test mutating func aWindowFromDaysBeforeIsInFrontInTheRange() throws {
    front(5, "09:00")
    let result = try result("10:00", "11:00")
    #expect(result.windows.map(\.range) == [TimeRange(start: time(7, "10:00"), end: time(7, "11:00"))])
    #expect(result.windows.map(\.window) == [Self.editor])
    #expect(try loadedFronts("10:00", "11:00") == ["id-1001"])
  }

  @Test mutating func ofTwoWindowsFromDaysBeforeOnlyTheLatestIsLoaded() throws {
    front(4, "09:00", .withheld)
    front(5, "09:00")
    let result = try result("10:00", "11:00")
    #expect(result.windows.map(\.window) == [Self.editor])
    #expect(try loadedFronts("10:00", "11:00") == ["id-1002"])
  }

  @Test mutating func aWindowEndsWithTheFirstOfTwoRunningTimes() throws {
    day.appRuns = [
      AppRun(startedAt: time(6, "00:00"), lastAliveAt: time(6, "02:00"), stoppedAt: time(6, "02:00")),
      AppRun(startedAt: time(6, "01:30"), lastAliveAt: time(7, "15:00"), stoppedAt: time(7, "15:00")),
    ]
    front(6, "01:40")
    #expect(try result("10:00", "11:00").windows.isEmpty)
    #expect(try loadedFronts("10:00", "11:00") == ["id-1001"])
  }

  /// The turn started two days before, while client B was pinned.
  @Test mutating func aTurnFromDaysBeforeKeepsThePinItStartedUnder() throws {
    seen("ses-a", folder: "/work/a", 1, "10:00")
    add(.pinStarted(clientID: "client-b", projectID: nil), nil, 5, "09:00", from: .manual)
    prompt("ses-a", 5, "10:00")
    add(.pinEnded, nil, 5, "11:00", from: .manual)
    add(.runStarted, "ses-a", 7, "10:00")
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "10:30")
    #expect(try result("09:00", "11:00").agentRuns.map(\.target) == [clientB])
  }

  /// The app ran while the turn started, and stopped long before the range. Without that running time the pin of then
  /// would not count.
  @Test mutating func aTurnFromDaysBeforeKeepsThePinOfARunningTimeThatIsOver() throws {
    day.appRuns = [
      AppRun(startedAt: time(5, "08:00"), lastAliveAt: time(5, "12:00"), stoppedAt: time(5, "12:00")),
      AppRun(startedAt: time(7, "08:00"), lastAliveAt: time(9, "00:00"), stoppedAt: time(9, "00:00")),
    ]
    seen("ses-a", folder: "/work/a", 1, "10:00")
    add(.pinStarted(clientID: "client-b", projectID: nil), nil, 5, "09:00", from: .manual)
    prompt("ses-a", 5, "10:00")
    add(.runStarted, "ses-a", 7, "10:00")
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "10:30")
    #expect(try result("09:00", "11:00").agentRuns.map(\.target) == [clientB])
  }

  @Test mutating func aPinFromDaysBeforeIsOn() throws {
    add(.pinStarted(clientID: "client-b", projectID: nil), nil, 5, "09:00", from: .manual)
    let result = try result("10:00", "11:00")
    #expect(result.attention.map(\.target) == [clientB])
    #expect(result.lines.map(\.attentionSeconds) == [3600])
  }

  /// Both start in the same millisecond, and the order of the identifiers decides.
  @Test mutating func ofTwoPinsInOneMomentTheLaterIdentifierIsOn() throws {
    add(.pinStarted(clientID: "client-a", projectID: nil), nil, 5, "09:00", from: .manual)
    add(.pinStarted(clientID: "client-b", projectID: nil), nil, 5, "09:00", from: .manual)
    #expect(try result("10:00", "11:00").attention.map(\.target) == [clientB])
  }

  /// The first run of the app was alive a minute before `now`, but another started since, so it is over.
  @Test mutating func onlyTheRunningTimeThatStartedLastCanStillGoOn() throws {
    day.now = time(7, "12:00")
    day.appRuns = [
      AppRun(startedAt: time(7, "08:00"), lastAliveAt: time(7, "11:59"), stoppedAt: nil),
      AppRun(startedAt: time(9, "08:00"), lastAliveAt: time(9, "09:00"), stoppedAt: nil),
    ]
    add(.pinStarted(clientID: "client-b", projectID: nil), nil, 7, "09:00", from: .manual)
    #expect(
      try result("11:00", "13:00").attention.map(\.range)
        == [TimeRange(start: time(7, "11:00"), end: time(7, "11:59"))])
  }

  @Test mutating func aPinOfARunningTimeThatEndedBeforeIsNotOn() throws {
    day.appRuns = [
      AppRun(startedAt: time(5, "08:00"), lastAliveAt: time(6, "08:00"), stoppedAt: nil),
      AppRun(startedAt: time(7, "08:00"), lastAliveAt: time(9, "00:00"), stoppedAt: nil),
    ]
    add(.pinStarted(clientID: "client-b", projectID: nil), nil, 5, "09:00", from: .manual)
    #expect(try result("10:00", "11:00").attention.isEmpty)
  }

  /// Open from two days before, and still going on: the limit of two hours is what ends it, on that first day.
  @Test mutating func anOpenRunAndASleepFromDaysBeforeCount() throws {
    seen("ses-a", folder: "/work/a", 1, "10:00")
    add(.runStarted, "ses-a", 5, "10:00")
    // One hour runs before the sleep, and one after it.
    add(.systemSlept, nil, 5, "11:00", from: .presence)
    add(.systemWoke, nil, 7, "10:30", from: .presence)
    add(.runAlive, "ses-a", 7, "10:31")
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "15:00")
    #expect(
      try result("10:00", "12:00").agentRuns.map(\.range)
        == [TimeRange(start: time(7, "10:30"), end: time(7, "11:30"))])
  }

  /// The wake of 5 January was lost, so the next input ends that sleep: 30 min before it and 90 min after it.
  @Test mutating func aSleepBeforeTheRangeEndsAtTheNextPresenceWhenItsWakeWasLost() throws {
    seen("ses-a", folder: "/work/a", 1, "10:00")
    add(.runStarted, "ses-a", 6, "10:00")
    add(.systemSlept, nil, 6, "10:30", from: .presence)
    add(.inputMinute(lastInputAt: time(7, "09:00")), nil, 7, "09:00", from: .presence)
    add(.systemSlept, nil, 7, "09:10", from: .presence)
    add(.systemWoke, nil, 7, "09:20", from: .presence)
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "15:00")
    // 30 + 10 min are used up at 09:20, and 80 are left.
    #expect(
      try result("10:00", "12:00").agentRuns.map(\.range)
        == [TimeRange(start: time(7, "10:00"), end: time(7, "10:40"))])
  }

  /// An input was recorded in the sleep, so the wake is not what follows it: 30 min before the sleep and 90 after it.
  @Test mutating func aSleepBeforeTheRangeEndsAtItsWake() throws {
    seen("ses-a", folder: "/work/a", 1, "10:00")
    add(.runStarted, "ses-a", 6, "10:00")
    add(.systemSlept, nil, 6, "10:30", from: .presence)
    add(.inputMinute(lastInputAt: time(6, "10:31")), nil, 6, "10:31", from: .presence)
    add(.systemWoke, nil, 7, "09:00", from: .presence)
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "15:00")
    #expect(
      try result("10:00", "12:00").agentRuns.map(\.range)
        == [TimeRange(start: time(7, "10:00"), end: time(7, "10:30"))])
  }

  @Test mutating func aSleepLongAgoWhoseWakeWasLostIsOver() throws {
    add(.systemSlept, nil, 5, "09:00", from: .presence)
    add(.inputMinute(lastInputAt: time(5, "10:00")), nil, 5, "10:00", from: .presence)
    add(.pinStarted(clientID: "client-b", projectID: nil), nil, 5, "11:00", from: .manual)
    #expect(try result("10:00", "11:00").attention.map(\.target) == [clientB])
  }

  /// The day is that of Tokyo, where the owner went in the days before, and so is the rule of that day.
  @Test mutating func theTimeZoneFromDaysBeforeDecidesTheDay() throws {
    add(.timezoneChanged(identifier: "Asia/Tokyo"), nil, 2, "10:00", from: .presence)
    add(.pinStarted(clientID: "client-b", projectID: nil), nil, 5, "09:00", from: .manual)
    #expect(try result("20:00", "21:00").lines.map(\.day) == ["2026-01-08"])
  }

  /// The terminal has shown the session for hours, and only its signs of life are near. Those of the second terminal
  /// say something else than its last change, so they speak for themselves.
  @Test mutating func whatATerminalShowsNamesTheChangeThatPutItThere() throws {
    seen("ses-a", folder: "/work/a", 1, "10:00")
    add(.viewChanged(instanceID: "win", focus: .focused), "ses-a", 7, "06:00", from: .terminal)
    add(.viewAlive(instanceID: "win"), "ses-a", 7, "10:00", from: .terminal)
    input("10:00", "10:01")
    #expect(try result("10:00", "10:01").attention.map(\.evidence) == [["id-1004", "id-1002"]])

    add(.viewChanged(instanceID: "win", focus: .focused), "ses-gone", 7, "07:00", from: .terminal)
    #expect(try result("10:00", "10:01").attention.map(\.evidence) == [["id-1004", "id-1003"]])
  }

  /// The subagent that the correction names did nothing near the range.
  @Test mutating func aCorrectionOfASubagentElsewhereAppliesToItsSession() throws {
    seen("ses-top", folder: "/work/a", 1, "10:00")
    seen("ses-child", folder: "/work/a", parent: "ses-top", 14, "10:00")
    add(.runStarted, "ses-top", 7, "10:00")
    add(.runEnded(outcome: .succeeded), "ses-top", 7, "10:30")
    day.corrections = [
      Correction(
        id: "cor", kind: .assign, sessionID: "ses-child", startAt: nil, endAt: nil, clientID: "client-b",
        projectID: nil, createdAt: 1, revertedAt: nil)
    ]
    #expect(try result("09:00", "11:00").agentRuns.map(\.target) == [clientB])
  }

  // MARK: What is asked for

  @Test mutating func aGivenConfigurationReplacesTheStoredOne() throws {
    seen("ses-a", folder: "/work/a", 1, "10:00")
    add(.runStarted, "ses-a", 7, "10:00")
    add(.runEnded(outcome: .succeeded), "ses-a", 7, "10:30")
    let preview = ConfigHistory(versions: [version(1, folder: "/work", client: "client-b", from: "2026-01-01")])
    #expect(try result("09:00", "11:00").agentRuns.map(\.target) == [clientA])
    #expect(try result("09:00", "11:00", config: preview).agentRuns.map(\.target) == [clientB])
  }

  /// The margin comes from the given configuration: here an input 50 min after the range still closes the gap.
  @Test mutating func theMarginIsThatOfTheGivenConfiguration() throws {
    let long = GlobalSettings(
      idleAfterSeconds: 3600, attendedWaitLimitSeconds: 0, readingSecondsPer1000Tokens: 0, readingLimitSeconds: 0,
      agentRunLimitSeconds: 7200, roundingStepMinutes: 6, roundingMode: .up)
    let preview = ConfigHistory(versions: [
      ConfigVersion(
        version: 1,
        document: ConfigDocument(
          settings: long, clients: [], ignoredFolders: [], sharedFolders: [],
          ignoredSites: [], ignoredApps: [], capture: .defaults),
        origin: .file,
        acceptedAt: 1, appliesFrom: "2026-01-01", undone: false)
    ])
    input("10:00", "10:55")
    #expect(try unassignedAttention("10:00", "10:05", config: preview) == 300)
    #expect(try unassignedAttention("10:00", "10:05") == 0)
  }

  /// `now` is long after the range, and what the owner is on then is part of the result.
  @Test mutating func whatTheOwnerIsOnNowDoesNotDependOnTheRange() throws {
    add(.pinStarted(clientID: "client-b", projectID: nil), nil, 19, "20:00", from: .manual)
    #expect(try result("10:00", "11:00").now == .client(clientID: "client-b", projectID: nil))
  }

  @Test mutating func theLongestAndTheEmptiestRangesCanBeAskedFor() throws {
    add(.pinStarted(clientID: "client-b", projectID: nil), nil, 5, "09:00", from: .manual)
    let loader = try day.loader()
    for range in [
      TimeRange(start: .min, end: .max), TimeRange(start: 0, end: 0), TimeRange(start: .max, end: .max),
      TimeRange(start: .min, end: .min), TimeRange(start: time(9, "00:00"), end: time(8, "00:00")),
    ] {
      let loaded = Calculation.run(try loader.calculationInput(range: range, now: day.now, config: nil))
      #expect(loaded == Calculation.run(day.everything(range)))
    }
  }

  /// A day in the middle of months loads that day, and not the months.
  @Test mutating func onlyWhatIsNeededIsLoaded() throws {
    for date in 1...19 as ClosedRange<Int64> {
      seen("ses-\(date)", folder: "/work/a", date, "10:00")
      add(.runStarted, "ses-\(date)", date, "10:00")
      add(.runEnded(outcome: .succeeded), "ses-\(date)", date, "10:30")
    }
    let range = TimeRange(start: time(7, "00:00"), end: time(8, "00:00"))
    let input = try day.loader().calculationInput(range: range, now: day.now, config: nil)
    #expect(Set(input.observations.compactMap(\.sessionID)) == ["ses-7"])
    #expect(input.range == range && input.now == day.now)
  }
}
