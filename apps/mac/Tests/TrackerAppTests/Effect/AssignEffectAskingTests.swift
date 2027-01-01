import Testing
import TrackerCore

@testable import TrackerApp

private struct LoaderWithConfigs: CalculationLoading {
  let loader: FakeLoader
  let configs = SharedValue<[ConfigHistory?]>([])

  var changes: AsyncStream<Void> { loader.changes }

  func calculationInput(range: TimeRange, now: Int64, config: ConfigHistory?) throws -> CalculationInput {
    configs.update { $0.append(config) }
    return try loader.calculationInput(range: range, now: now, config: config)
  }
}

@MainActor @Suite struct AssignEffectAskingTests {
  private static let failure = "The effect could not be calculated."

  @Test func theEffectIsTheDifferenceOfTwoCalculationsOverTheReach() async throws {
    let bench = AssignEffectBench()
    let correction = bench.assignment()
    let asked = AssignEffect.Asked(correction: correction, sessionTitle: "Tidy up")
    bench.ask(correction)
    #expect(bench.effect.state == .loading(asked))
    await until { bench.effect.state.effect != nil }
    let effect = try #require(bench.effect.state.effect)
    #expect(bench.effect.state == .ready(asked, effect) && bench.effect.failure == nil)

    let before = Calculation.run(bench.input)
    var day = bench.loader.day.value
    day.corrections = [correction]
    let after = Calculation.run(day.input(now: bench.now.value))
    let differences = Billing.differences(before: before.lines, after: after.lines)
    #expect(!differences.isEmpty && effect.lines.map(\.difference) == differences)
    let unassigned = UnassignedDay.differences(before: before.unassigned, after: after.unassigned)
    #expect(!unassigned.isEmpty && effect.unassigned == unassigned)
  }

  @Test func theTimeWithoutAClientIsOnlyThatOfTheDaysOnWhichItChanges() async throws {
    var day = InventedDay()
    day.appRuns = [AppRun(startedAt: InventedDay.at("08:00"), lastAliveAt: InventedDay.at("60:00"), stoppedAt: nil)]
    day.seen("ses-tools", in: "/play/tools", title: "Tidy up")
    day.work(on: "ses-tools", from: "09:00", until: "10:00")
    day.work(on: "ses-tools", from: "57:00", until: "58:00")
    day.seen("ses-other", in: "/play/other", at: "32:30")
    day.work(on: "ses-other", from: "33:00", until: "34:00")
    let bench = AssignEffectBench(day)
    bench.now.value = InventedDay.at("60:00")
    let effect = try #require(await bench.untilReady(bench.assignment())).effect
    let reach = try #require(Calculation.reach(ofSession: "ses-tools", in: bench.input))
    let input = try bench.loader.calculationInput(range: reach, now: bench.now.value, config: nil)
    let days = Calculation.run(input).unassigned
    try #require(days.count == 3)
    #expect(effect.unassigned.map(\.day) == [days[0].day, days[2].day])
    #expect(effect.unassigned.before != UnassignedTime.total(days))
  }

  @Test func oneLoadCoversTheReachAtTheMomentOfTheInputOffTheMainThread() async throws {
    let bench = AssignEffectBench(.ofTwoDays())
    bench.now.value = InventedDay.at("36:00")
    let correction = bench.assignment()
    let input = bench.input
    bench.now.value += 1000
    bench.effect.ask(correction, sessionTitle: nil, in: input)
    await until { bench.effect.state.effect != nil }
    let reach = try #require(Calculation.reach(ofSession: "ses-tools", in: input))
    #expect(reach == TimeRange(start: InventedDay.range.start, end: InventedDay.range.end + 86_400_000))
    #expect(
      bench.loader.calls.value == [.init(range: reach, now: InventedDay.at("36:00"), isOnMainThread: false)])
    #expect(bench.snapshots.calls.value.map(\.isOnMainThread) == [false])
  }

  @Test func anEarlierDayStoredSinceTheInputIsLoadedToo() async throws {
    let bench = AssignEffectBench(.ofTwoDays())
    let now = InventedDay.at("36:00")
    let older = InventedDay.ofTwoDays(isFirstRecorded: false).input(now: now)
    bench.effect.ask(bench.assignment(), sessionTitle: nil, in: older)
    await until { bench.effect.state.effect != nil }
    let effect = try #require(bench.effect.state.effect)
    #expect(effect.lines.map(\.difference.day) == ["2026-01-15", "2026-01-16"])
    let (start, midnight) = (InventedDay.range.start, InventedDay.range.end)
    let end = midnight + 86_400_000
    #expect(
      bench.loader.calls.value == [
        .init(range: TimeRange(start: midnight, end: end), now: now, isOnMainThread: false),
        .init(range: TimeRange(start: start, end: end), now: now, isOnMainThread: false),
      ])
  }

  @Test func theLoadTakesTheStoredConfiguration() async {
    let bench = AssignEffectBench()
    let loader = LoaderWithConfigs(loader: bench.loader)
    let effect = AssignEffect(calculation: loader, snapshots: bench.snapshots, actions: bench.actions)
    effect.ask(bench.assignment(), sessionTitle: nil, in: bench.input)
    await until { effect.state.effect != nil }
    #expect(loader.configs.value == [nil])
  }

  @Test func aSessionTheInputDoesNotHoldLoadsNothing() async {
    let bench = AssignEffectBench()
    bench.ask(bench.assignment(of: "ses-unknown"))
    await until { bench.effect.failure != nil }
    #expect(bench.effect.state == .idle && bench.effect.failure?.text == Self.failure)
    #expect(bench.loader.calls.value.isEmpty)
  }

  @Test func theLinesOfAllDaysShowAndThoseInASavedReportAreMarked() async throws {
    let bench = AssignEffectBench(.ofTwoDays())
    bench.now.value = InventedDay.at("36:00")
    bench.snapshots.stored.value = [
      ReportSnapshot(of: "client-b", from: "2026-01-01", to: "2026-01-15"),
      ReportSnapshot(of: "client-a", from: "2026-01-01", to: "2026-01-31"),
    ]
    let effect = try #require(await bench.untilReady(bench.assignment())).effect
    #expect(effect.lines.map(\.difference.day) == ["2026-01-15", "2026-01-16"])
    #expect(effect.lines.map(\.difference.clientID) == ["client-b", "client-b"])
    #expect(effect.lines.map(\.isInSavedReport) == [true, false])
  }

  @Test func aLineThatGoesAwayIsMarkedByItsDayBefore() async throws {
    let bench = AssignEffectBench()
    bench.snapshots.stored.value = [ReportSnapshot(of: "client-a", from: InventedDay.day, to: InventedDay.day)]
    var day = InventedDay()
    day.seen("ses-copy", in: "/work/a")
    day.work(on: "ses-copy", from: "09:00", until: "10:00")
    bench.loader.day.value = day
    let effect = try #require(await bench.untilReady(bench.assignment(of: "ses-copy"))).effect
    #expect(effect.lines.map(\.difference.clientID) == ["client-a", "client-b"])
    #expect(effect.lines.first?.difference.after == nil)
    #expect(effect.lines.map(\.isInSavedReport) == [true, false])
  }

  @Test func aCorrectionThatChangesNothingHasNoLine() async throws {
    var day = InventedDay()
    day.seen("ses-copy", in: "/work/a")
    day.work(on: "ses-copy", from: "09:00", until: "10:00")
    let bench = AssignEffectBench(day)
    let effect = try #require(await bench.untilReady(bench.assignment(of: "ses-copy", to: "client-a"))).effect
    #expect(effect.lines.isEmpty && effect.unassigned.isEmpty)
    #expect(bench.snapshots.calls.value.isEmpty)
  }

  @Test func ofTwoAsksTheSecondShowsAlsoWhenTheFirstEndsLast() async throws {
    let bench = AssignEffectBench()
    let (first, second) = (bench.assignment(to: "client-a"), bench.assignment())
    bench.loader.heldCalls.value = [1]
    bench.ask(first)
    await until { bench.loader.calls.value.count == 1 }
    let ready = try #require(await bench.untilReady(second))
    #expect(bench.effect.state == .ready(ready.asked, ready.effect))
    bench.loader.heldCalls.value = []
    await bench.untilADroppedLoadIsOver(loads: 2)
    #expect(bench.effect.state == .ready(ready.asked, ready.effect))
  }

  @Test func aLoadThatThrowsShowsItsFailureUntilTheNextAsk() async throws {
    let bench = AssignEffectBench()
    bench.loader.failure.value = SampleError("database is locked")
    bench.ask(bench.assignment())
    await until { bench.effect.failure != nil }
    #expect(bench.effect.state == .idle)
    #expect(bench.effect.failure == Explanation(text: Self.failure, technical: "database is locked"))
    bench.loader.failure.value = nil
    bench.ask(bench.assignment())
    #expect(bench.effect.failure == nil)
    await until { bench.effect.state.effect != nil }
    #expect(bench.effect.state.effect != nil)
  }

  @Test func savedReportsThatCannotBeReadAreAFailureOfTheLoad() async {
    let bench = AssignEffectBench()
    bench.snapshots.failure.value = SampleError("database is locked")
    bench.ask(bench.assignment())
    await until { bench.effect.failure != nil }
    #expect(bench.effect.state == .idle && bench.effect.failure?.text == Self.failure)
  }

  @Test func pinnedTimeWithoutInputIsLostAndNobodyGainsIt() async throws {
    var day = InventedDay()
    day.seen("ses-copy", in: "/work/a")
    day.add(.pinStarted(clientID: "client-b", projectID: nil), from: .manual, at: "09:00")
    day.inFront("ses-copy", from: "09:00", until: "10:00")
    day.view("ses-copy", .notFocused, at: "10:00")
    day.add(.pinEnded, from: .manual, at: "11:00")
    let bench = AssignEffectBench(day)
    let effect = try #require(await bench.untilReady(bench.assignment(of: "ses-copy", to: "client-a"))).effect
    let line = try #require(effect.lines.first?.difference)
    #expect(effect.lines.count == 1 && line.clientID == "client-b")
    let (before, after) = (try #require(line.before), line.after?.attentionHours ?? 0)
    #expect(after < before.attentionHours)
  }

  @Test func clientsAndProjectsHaveTheNamesOfTheLoadedDocument() async throws {
    var day = InventedDay.ofWork()
    day.clients = [
      InventedDay.clientA,
      ConfigClient(
        id: "client-b", name: "Client B", archived: false, terms: .defaults,
        projects: [ConfigProject(id: "website", name: "Website", archived: false)], folders: [], sites: [], apps: []),
    ]
    let bench = AssignEffectBench(day)
    for (target, project, names) in [
      ("client-b", "website", ["Client B", "Website"]), ("client-b", "shop", ["Client B", "shop"]),
      ("client-c", "website", ["client-c", "website"]),
    ] {
      let correction = bench.actions.assignment(of: .session("ses-tools"), to: target, projectID: project)
      let line = try #require(await bench.untilReady(correction)).effect.lines.first
      #expect([line?.client, line?.project] == names)
      bench.effect.cancel()
    }
  }

  @Test(arguments: [("a", 1), ("~", 0)] as [(String, Int64)])
  func aLaterCorrectionOfTheSessionKeepsTheAssignmentFromChangingIt(id: String, later: Int64) async throws {
    var day = InventedDay.ofWork()
    day.corrections = [
      Correction(
        id: id, kind: .assign, sessionID: "ses-tools", startAt: nil, endAt: nil, clientID: "client-a", projectID: nil,
        createdAt: InventedDay.at("12:00") + later, revertedAt: nil)
    ]
    let bench = AssignEffectBench(day)
    let effect = try #require(await bench.untilReady(bench.assignment())).effect
    #expect(effect.lines.isEmpty && effect.unassigned.isEmpty)
  }

  @Test func cancelWhileLoadingDropsTheLoad() async {
    let bench = AssignEffectBench()
    bench.loader.isHeld.value = true
    bench.ask(bench.assignment())
    await until { bench.loader.calls.value.count == 1 }
    #expect(bench.loader.calls.value.count == 1)
    bench.effect.cancel()
    #expect(bench.effect.state == .idle)
    bench.loader.isHeld.value = false
    await bench.untilADroppedLoadIsOver(loads: 1)
    #expect(bench.effect.state == .idle && bench.effect.failure == nil)
    #expect(bench.corrections.calls.value.isEmpty)
  }

  @Test func cancelTakesAFailedLoadAway() async {
    let bench = AssignEffectBench()
    bench.ask(bench.assignment(of: "ses-unknown"))
    await until { bench.effect.failure != nil }
    #expect(bench.effect.failure != nil)
    bench.effect.cancel()
    #expect(bench.effect.state == .idle && bench.effect.failure == nil)
  }
}
