import Foundation
import Testing
import TrackerConfig
import TrackerCore
import TrackerTestSupport

@testable import TrackerApp

private struct ConfiguredLoader: CalculationLoading {
  let day: InventedDay
  let config: SharedValue<ConfigHistory>
  let calls = SharedValue<[TimeRange]>([])
  let ranOnMainThread = SharedValue(false)
  let failure = SharedValue<SampleError?>(nil)

  var changes: AsyncStream<Void> { AsyncStream { _ in } }

  func calculationInput(range: TimeRange, now: Int64, config: ConfigHistory?) throws -> CalculationInput {
    calls.update { $0.append(range) }
    if Thread.isMainThread { ranOnMainThread.value = true }
    if let failure = failure.value { throw failure }
    let input = day.input(range: range, now: now)
    return CalculationInput(
      observations: input.observations, imports: [], appRuns: input.appRuns, corrections: input.corrections,
      config: self.config.value, range: range, now: now)
  }
}

@MainActor private struct OfferBench {
  let loader: ConfiguredLoader
  let snapshots = FakeSnapshots()
  let config: FakeConfigService
  let model: RuleOfferModel
  let now: Int64

  init(
    _ day: InventedDay = .ofWork(), config history: ConfigHistory? = nil, now: Int64 = InventedDay.at("12:00"),
    overview: ConfigOverview = .sample()
  ) {
    self.now = now
    loader = ConfiguredLoader(day: day, config: SharedValue(history ?? day.input().config))
    config = FakeConfigService(overview)
    model = RuleOfferModel(calculation: loader, snapshots: snapshots, config: config, now: { now })
  }

  static let target = AssignTarget(clientID: "client-b", projectID: nil, client: "Client B", project: nil)

  func offer(_ session: String = "ses-tools", to target: AssignTarget = Self.target) throws {
    let input = try loader.calculationInput(range: InventedDay.range, now: now, config: nil)
    (loader.calls.value, loader.ranOnMainThread.value) = ([], false)
    let result = Calculation.run(input)
    model.offer(for: result.sessions.first { $0.id == session }, to: target, in: input)
  }

  func change(_ change: RuleOfferTests.Change) {
    let document = loader.config.value.current
    let changed =
      switch change {
      case .parentShared: document.replacing(sharedFolders: [ConfigSharedFolder(path: "/play")])
      case .folderShared: document.replacing(sharedFolders: [ConfigSharedFolder(path: "/play/tools")])
      case .parentIgnored: document.replacing(ignoredFolders: ["/play"])
      case .clientArchived:
        document.replacing(clients: document.clients.map { $0.id == "client-b" ? $0.replacing(archived: true) : $0 })
      }
    loader.config.value = loader.config.value.adding(changed, appliesFrom: "2026-01-01")
  }

  func untilReady() async throws -> AssignEffect.Effect {
    await until { model.preview.effect != nil }
    return try #require(model.preview.effect)
  }
}

extension RuleOfferModel.Preview {
  fileprivate var effect: AssignEffect.Effect? { if case .ready(let effect) = self { effect } else { nil } }
}

@MainActor @Suite struct RuleOfferTests {
  @Test func aFolderWithoutARuleIsOfferedFromToday() async throws {
    let bench = OfferBench()
    try bench.offer()
    #expect(bench.model.rule == .init(folder: "/play/tools", target: OfferBench.target))
    #expect(bench.model.day == InventedDay.day && bench.model.preview == .loading)
    _ = try await bench.untilReady()
    #expect(bench.loader.calls.value == [InventedDay.range] && !bench.loader.ranOnMainThread.value)
    #expect(bench.config.calls.isEmpty)
  }

  @Test func aSharedFolderAnIgnoredOneAndOneWithItsOwnRuleAreNotOffered() throws {
    let shared = InventedDay.ofASharedFolder()
    let ofShared = OfferBench(shared.day, config: shared.config)
    try ofShared.offer()
    #expect(ofShared.model.rule == nil)
    let ignoring = InventedDay.document([InventedDay.clientA, InventedDay.clientB]).replacing(
      ignoredFolders: ["/work"])
    let ofIgnored = OfferBench(config: InventedDay.history(of: ignoring))
    try ofIgnored.offer("ses-copy")
    #expect(ofIgnored.model.rule == nil)
    let ofClient = OfferBench()
    try ofClient.offer("ses-copy")
    #expect(ofClient.model.rule == nil)
  }

  @Test func aFolderBelowARuleIsOfferedOnlyForAnotherClient() throws {
    var day = InventedDay.ofWork()
    day.seen("ses-below", in: "/work/a/site")
    day.inFront("ses-below", from: "11:51", until: "11:58")
    day.input(from: "11:51", until: "11:58")
    let bench = OfferBench(day)
    try bench.offer("ses-below", to: AssignTarget(clientID: "client-a", projectID: nil, client: "", project: nil))
    #expect(bench.model.rule == nil)
    try bench.offer("ses-below")
    #expect(bench.model.rule?.folder == "/work/a/site")
  }

  @Test(arguments: ["2026-01-16", "2026-01-15"]) func thePreviewIsWhatDiffersOnceTheRuleIsSaved(day: LocalDay)
    async throws
  {
    let now = InventedDay.at("36:00")
    var twoDays = InventedDay.ofTwoDays()
    twoDays.add(.promptSent(messageID: "msg-1", automation: false), session: "ses-tools", at: "33:00")
    let bench = OfferBench(twoDays, now: now)
    try bench.offer()
    _ = try await bench.untilReady()
    bench.model.choose(day)
    let effect = try await bench.untilReady()
    bench.model.choose(day)
    await bench.model.save()
    guard case .submit(let document, let appliesFrom, versionInForce: 1)? = bench.config.calls.last else {
      Issue.record("nothing was submitted")
      return
    }
    #expect(appliesFrom == day && bench.model.rule == nil)

    let both = TimeRange(start: InventedDay.range.start, end: InventedDay.range.end + 86_400_000)
    let before = try bench.loader.calculationInput(range: both, now: now, config: nil)
    bench.loader.config.value = before.config.adding(document, appliesFrom: day)
    let after = try bench.loader.calculationInput(range: both, now: now, config: nil)
    let differences = Billing.differences(before: Calculation.run(before).lines, after: Calculation.run(after).lines)
    #expect(effect.lines.map(\.difference) == differences)
    #expect(differences.map(\.day) == (day == "2026-01-15" ? ["2026-01-15", "2026-01-16"] : ["2026-01-16"]))
  }

  @Test func aLineInASavedReportIsMarked() async throws {
    let bench = OfferBench()
    bench.snapshots.stored.value = [ReportSnapshot(of: "client-b", from: InventedDay.day, to: InventedDay.day)]
    try bench.offer()
    #expect(try await bench.untilReady().lines.map(\.isInSavedReport) == [true])
  }

  @Test func theDocumentThatIsSubmittedKeepsEveryOtherValue() async throws {
    let data = try Data(contentsOf: Fixtures.url("config/stored/every-value.json"))
    let document = try JSONDecoder().decode(ConfigDocument.self, from: data)
    let bench = OfferBench(config: InventedDay.history(of: document))
    try bench.offer()
    _ = try await bench.untilReady()
    await bench.model.save()
    let clients = document.clients.map { client in
      client.id == "client-b"
        ? client.replacing(folders: client.folders + [ConfigFolder(path: "/play/tools", projectID: nil)]) : client
    }
    #expect(
      bench.config.calls == [
        .submit(document.replacing(clients: clients), appliesFrom: InventedDay.day, versionInForce: 1)
      ])
  }

  @Test(
    arguments: [
      (
        SubmitResult.invalid([ConfigIssue(code: .duplicatePath, path: "/clients", mark: nil, detail: "Twice.")]),
        "Twice."
      ),
      (.notLatest, nil), (.fileChanged, nil), (.fileInvalid, nil), (.fileConflict, nil), (.noSuchDay, nil),
      (.textWouldLoseValues, nil),
    ] as [(SubmitResult, String?)])
  func aSaveThatIsRefusedShowsWhyAndKeepsTheRuleAndItsDay(result: SubmitResult, technical: String?) async throws {
    let bench = OfferBench()
    bench.config.set { $0.submit = { result } }
    try bench.offer()
    bench.model.choose("2026-01-14")
    _ = try await bench.untilReady()
    await bench.model.save()
    #expect(bench.model.failure != nil && bench.model.failure?.technical == technical)
    #expect(bench.model.rule?.folder == "/play/tools" && bench.model.day == "2026-01-14")
    await until { bench.model.preview.effect != nil }
    #expect(bench.model.preview.effect != nil && !bench.model.isSaving && bench.model.failure != nil)
  }

  @Test func theRefusalsDifferInTheirWords() {
    let refusals: [SubmitResult] = [
      .notLatest, .invalid([]), .fileChanged, .fileInvalid, .fileConflict, .noSuchDay, .textWouldLoseValues,
    ]
    #expect(Set(refusals.compactMap { RuleOfferModel.refusal(of: $0)?.text }).count == refusals.count)
    #expect(RuleOfferModel.refusal(of: .accepted(version: 2)) == nil)
  }

  @Test func aSaveThatThrowsShowsTheErrorAndKeepsTheRuleAndItsDay() async throws {
    let bench = OfferBench()
    bench.config.set { $0.submit = { throw SampleError("database is locked") } }
    try bench.offer()
    bench.model.choose("2026-01-14")
    _ = try await bench.untilReady()
    await bench.model.save()
    #expect(
      bench.model.failure == Explanation(text: "The rule could not be saved.", technical: "database is locked"))
    #expect(bench.model.rule?.folder == "/play/tools" && bench.model.day == "2026-01-14")
  }

  @Test func aConfigurationThatChangedSinceThePreviewIsNotWrittenOver() async throws {
    let bench = OfferBench()
    try bench.offer()
    _ = try await bench.untilReady()
    let shown = bench.loader.config.value.current
    bench.loader.config.value = bench.loader.config.value.adding(
      shown.replacing(ignoredFolders: ["/other"]), appliesFrom: "2026-01-01")
    bench.config.set { $0.submit = { .notLatest } }
    await bench.model.save()
    #expect(bench.model.rule != nil && bench.model.preview == .loading)
    #expect(bench.model.failure?.text == "The configuration changed after this was shown. Nothing was saved.")
    _ = try await bench.untilReady()
    #expect(bench.model.failure != nil)
    await bench.model.save()
    let submitted = bench.config.calls.map { call -> (ignored: [String], version: Int?) in
      if case .submit(let document, _, let version) = call { (document.ignoredFolders, version) } else { ([], nil) }
    }
    #expect(submitted.map(\.version) == [1, 2] && submitted.map(\.ignored) == [[], ["/other"]])
  }

  @Test func aPreviewThatCannotBeLoadedSavesNothing() async throws {
    let bench = OfferBench()
    try bench.offer()
    _ = try await bench.untilReady()
    bench.loader.failure.value = SampleError("database is locked")
    bench.model.choose("2026-01-14")
    await until { bench.model.preview == .failed }
    #expect(bench.model.failure?.text == "The effect of the rule could not be calculated.")
    await bench.model.save()
    #expect(bench.config.calls.isEmpty && bench.model.rule != nil)
  }

  enum Change: CaseIterable {
    case parentShared, folderShared, parentIgnored, clientArchived

    var obstacle: FolderRuleObstacle {
      switch self {
      case .parentShared, .folderShared: .shared
      case .parentIgnored: .ignored
      case .clientArchived: .noSuchTarget
      }
    }
  }

  @Test(arguments: Change.allCases, [true, false])
  func aRuleThatMayNotBeAddedAnyMoreIsNotSaved(change: Change, isByAnotherDay: Bool) async throws {
    let bench = OfferBench()
    try bench.offer()
    _ = try await bench.untilReady()
    bench.change(change)
    if isByAnotherDay {
      bench.model.choose("2026-01-14")
    } else {
      bench.config.set { $0.submit = { .notLatest } }
      await bench.model.save()
    }
    await until { bench.model.withdrawn != nil }
    let calls = bench.config.calls.count
    await bench.model.save()
    #expect(bench.model.rule == nil && calls == (isByAnotherDay ? 0 : 1) && bench.config.calls.count == calls)
    #expect(bench.model.withdrawn == RuleOfferModel.reason(of: change.obstacle) && bench.model.failure == nil)
  }

  @Test func aPreviewThatIsLoadedAgainShowsTheOldOneMeanwhileAndEndsTheOneUnderWay() async throws {
    let bench = OfferBench()
    try bench.offer()
    let effect = try await bench.untilReady()
    bench.model.follow(bench.loader.config.value.inForce)
    bench.model.renewToday()
    let shown = bench.loader.config.value.current
    bench.loader.config.value = bench.loader.config.value.adding(
      shown.replacing(ignoredFolders: ["/other"]), appliesFrom: "2026-01-01")
    bench.model.follow(bench.loader.config.value.inForce)
    #expect(bench.model.preview == .ready(effect))
    bench.change(.parentShared)
    bench.model.follow(bench.loader.config.value.inForce)
    #expect(bench.model.preview == .ready(effect))
    await until { bench.model.withdrawn != nil }
    #expect(bench.model.rule == nil && (2...3).contains(bench.loader.calls.value.count))
  }

  @Test func aPreviewThatFailedLoadsAgainOnlyWithAnotherConfiguration() async throws {
    let bench = OfferBench()
    try bench.offer()
    bench.loader.failure.value = SampleError("database is locked")
    await until { bench.model.preview == .failed }
    bench.model.follow(bench.loader.config.value.inForce)
    bench.loader.failure.value = nil
    bench.change(.parentShared)
    bench.model.follow(bench.loader.config.value.inForce)
    await until { bench.model.withdrawn != nil }
    #expect(bench.model.withdrawn != nil && bench.loader.calls.value.count == 2)
  }

  @Test func noDayAfterTodayIsChosen() throws {
    let bench = OfferBench()
    try bench.offer()
    bench.model.choose("2026-01-16")
    #expect(bench.model.day == InventedDay.day)
  }

  @Test func itSaysWhenTheFileIsWrittenAnew() async throws {
    let bench = OfferBench(overview: .sample(fileDiffersFromAppLayout: true))
    try bench.offer()
    _ = try await bench.untilReady()
    #expect(bench.model.replacesLayout)
  }
}

@MainActor @Suite struct RuleOfferOfTheDayTests {
  private func assigned(_ day: InventedDay, _ session: String) async throws -> DayBench {
    let bench = DayBench(day)
    await bench.show()
    await bench.model.untilAssigned(session, to: try #require(bench.model.target("client-b")))
    return bench
  }

  @Test func aRuleIsOfferedOnceTheSessionIsAssignedAndGoesWithTheUndo() async throws {
    let bench = try await assigned(.ofWork(), "ses-tools")
    #expect(bench.model.ruleOffer.rule?.folder == "/play/tools")
    await bench.model.undo()
    #expect(bench.model.ruleOffer.rule == nil)
  }

  @Test func aRuleThatIsRefusedLeavesTheAssignmentStored() async throws {
    let bench = try await assigned(.ofWork(), "ses-tools")
    bench.config.set { $0.submit = { .fileConflict } }
    await until { bench.model.ruleOffer.preview != .loading }
    await bench.model.saveRule()
    #expect(bench.model.ruleOffer.failure != nil && bench.model.shownPlace != nil)
    #expect(bench.corrections.stored.value.map(\.revertedAt) == [nil] && bench.model.canUndo)
  }

  @Test func noRuleIsOfferedWhereTheFolderHasOne() async throws {
    let bench = try await assigned(.ofWork(), "ses-copy")
    #expect(bench.model.ruleOffer.rule == nil && bench.model.canUndo)
  }

  @Test func thePreviewOfTheRuleLoadsAgainOnlyWithAnotherConfiguration() async throws {
    let bench = try await assigned(.ofWork(), "ses-tools")
    await until { bench.model.ruleOffer.preview != .loading }
    let loads = bench.loader.calls.value.count
    for _ in 0..<2 { await bench.loader.writes.again() }
    #expect(bench.model.ruleOffer.rule != nil)
    bench.loader.day.update { day in
      day.clients = day.clients.map { $0.id == "client-b" ? $0.replacing(archived: true) : $0 }
    }
    await bench.loader.writes.again()
    await until { bench.model.ruleOffer.withdrawn != nil }
    #expect(bench.model.ruleOffer.withdrawn != nil && bench.loader.calls.value.count == loads + 3 + 1)
  }

  @Test func thePreviewOfTheRuleLoadsAgainWhenTodayIsAnother() async throws {
    let bench = try await assigned(.ofWork(), "ses-tools")
    await until { bench.model.ruleOffer.preview != .loading }
    let loads = bench.loader.calls.value.count
    bench.now.value += 86_400_000
    bench.model.renewToday()
    await until { bench.loader.calls.value.count == loads + 1 }
    #expect(bench.loader.calls.value.count == loads + 1 && bench.model.ruleOffer.today == "2026-01-16")
  }

  @Test func noRuleIsOfferedWhenThePlaceIsPutAsideWhileTheAssignmentIsStored() async throws {
    let bench = DayBench()
    await bench.show()
    let target = try #require(bench.model.target("client-b"))
    await bench.model.assign(.session("ses-tools"), to: target)
    await until { bench.model.effect.state.effect != nil }
    let loads = bench.loader.calls.value.count
    bench.corrections.isHeld.value = true
    let storing = Task.immediate { await bench.model.assignShown() }
    bench.model.putAside(target)
    bench.corrections.isHeld.value = false
    await storing.value
    #expect(bench.model.ruleOffer.rule == nil && bench.model.shownPlace == nil && bench.model.canUndo)
    #expect(bench.loader.calls.value.count == loads)
  }
}
