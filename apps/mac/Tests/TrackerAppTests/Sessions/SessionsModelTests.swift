import Foundation
import Testing
import TrackerCore

@testable import TrackerApp

private final class ThreadLoggingStore: ObservationStoring {
  struct Call: Sendable {
    let query: ObservationQuery
    let isOnMainThread: Bool
  }

  let calls = SharedValue<[Call]>([])
  let recorded = SharedValue<[Observation]>([])
  let failure = SharedValue<SampleError?>(nil)

  func observations(_ query: ObservationQuery) throws -> [Observation] {
    calls.update { $0.append(Call(query: query, isOnMainThread: Thread.isMainThread)) }
    if let failure = failure.value { throw failure }
    return recorded.value.filter { observation in
      (query.range.map { $0.start <= observation.at && observation.at < $0.end } ?? true)
        && (query.kinds?.contains(observation.data.kind.rawValue) ?? true)
        && (query.sessionIDs.map { ids in observation.sessionID.map(ids.contains) ?? false } ?? true)
    }
  }

  func ingestHealth() throws -> IngestHealth { .sample() }
  func store(_ batch: SpoolBatch) throws -> Int { 0 }
  func insert(_ observations: [Observation], receivedAt: Int64) throws -> Int { 0 }
  func spoolPosition(file: String) throws -> Int64? { nil }
  func spoolFiles() throws -> Set<String> { [] }
  func forgetSpoolFile(_ file: String) throws {}
}

@MainActor @Suite struct SessionsModelTests {
  private static let hour: Int64 = 3_600_000

  private let store = ThreadLoggingStore()
  private let activity = RecordingActivity()
  private let model: SessionsModel

  init() {
    model = SessionsModel(
      store: store, activity: activity, now: { tenInTheMorningUTC },
      time: LocalTime(locale: Locale(identifier: "en_GB"), timeZone: .gmt))
  }

  private func record(_ session: String, _ data: ObservationData, hoursAgo: Int64) {
    store.recorded.update {
      $0.append(
        Observation(
          id: "\(session)-\($0.count)", source: .server, at: tenInTheMorningUTC - hoursAgo * Self.hour,
          sessionID: session,
          data: data))
    }
  }

  private func recordRun(_ session: String, from start: Int64, to end: Int64) {
    record(session, .runStarted, hoursAgo: start)
    record(session, .runEnded(outcome: .succeeded), hoursAgo: end)
  }

  private var rows: [String]? { model.list?.rows.map(\.id) }

  @Test func theStoreIsNeverReadOnTheMainThread() async {
    recordRun("ses-a", from: 2, to: 1)
    await model.refresh()
    model.popoverOpened()
    await model.refresh()
    #expect(store.calls.value.count == 4)
    #expect(store.calls.value.allSatisfy { !$0.isOnMainThread })
  }

  @Test func itReadsTheKindsOfALiveSessionOfTodayAndTheFactsOfTheirSessionsFromAnyDay() async throws {
    recordRun("ses-a", from: 2, to: 1)
    recordRun("ses-old", from: 40, to: 39)
    await model.refresh()
    let queries = store.calls.value.map(\.query)
    try #require(queries.count == 2)
    #expect(queries[0].range == ActivityDay(containing: tenInTheMorningUTC, timeZone: .gmt).range)
    #expect(queries[0].kinds?.union(["session.seen"]) == Set(LiveSession.kinds.map(\.rawValue)))
    #expect(queries[1].range == nil && queries[1].kinds == ["session.seen"] && queries[1].sessionIDs == ["ses-a"])
  }

  @Test func aSessionKeepsTheTitleItToldOnAnEarlierDay() async {
    record("ses-a", .sessionSeen(SessionFacts(directory: "/work/shop", title: "Fix the total")), hoursAgo: 40)
    recordRun("ses-a", from: 2, to: 1)
    await model.refresh()
    #expect(model.list?.rows.map(\.title) == ["Fix the total"])
    #expect(model.list?.rows.map(\.folder) == ["shop"])
  }

  @Test func withoutASessionTodayTheListIsEmptyAndNotMissing() async {
    #expect(model.list == nil)
    await model.refresh()
    #expect(rows == [])
  }

  @Test func aFailedReadIsShownKeepsTheListAndLosesNothingThatIsObserved() async {
    recordRun("ses-a", from: 2, to: 1)
    await model.refresh()
    store.failure.value = SampleError("database is locked")
    await model.refresh()
    #expect(
      activity.failures
        == [Explanation(text: "The sessions of today could not be read.", technical: "database is locked")])
    #expect(activity.isStoring && rows == ["ses-a"])
    store.failure.value = nil
    await model.refresh()
    #expect(activity.failures.isEmpty)
  }

  @Test func aFailedFirstReadIsToldInPlaceOfTheListUntilAReadSucceeds() async {
    store.failure.value = SampleError("database is locked")
    #expect(model.firstReadFailure == nil)
    await model.refresh()
    #expect(model.firstReadFailure == "The sessions of today could not be read." && model.list == nil)
    store.failure.value = nil
    await model.refresh()
    #expect(model.firstReadFailure == nil && rows == [])
    store.failure.value = SampleError("database is locked")
    await model.refresh()
    #expect(model.firstReadFailure == nil && rows == [])
  }

  @Test func theFocusMarksTheFirstRowOrTheOneThatWasMarkedBefore() async {
    recordRun("ses-a", from: 3, to: 2)
    recordRun("ses-b", from: 5, to: 4)
    model.markForFocus()
    #expect(model.marked == nil)
    await model.refresh()
    model.markForFocus()
    #expect(model.marked == "ses-a")
    model.moveMark(by: 1)
    #expect(model.marked == "ses-b")
    model.moveMark(by: 1)
    #expect(model.marked == "ses-b")
    model.mark(nil)
    model.markForFocus()
    #expect(model.marked == "ses-b")
    model.popoverOpened()
    #expect(model.marked == nil)
    model.markForFocus()
    #expect(model.marked == "ses-a")
  }

  @Test func aRowMarkedWithTheKeyboardHoldsItsPlace() async {
    recordRun("ses-a", from: 3, to: 2)
    await model.refresh()
    model.markForFocus()
    recordRun("ses-new", from: 1, to: 0)
    await model.refresh()
    #expect(rows == ["ses-a", "ses-new"] && model.marked == "ses-a")
    model.mark(nil)
    await model.refresh()
    #expect(rows == ["ses-a", "ses-new"])
    recordRun("ses-newer", from: 1, to: 0)
    await model.refresh()
    #expect(rows == ["ses-newer", "ses-a", "ses-new"])
  }

  @Test func onlyAReopenedPopoverTakesTheNewOrderOfTheRowsOver() async {
    recordRun("ses-a", from: 3, to: 2)
    recordRun("ses-b", from: 5, to: 4)
    model.popoverOpened()
    await model.refresh()
    #expect(rows == ["ses-a", "ses-b"] && !model.isSettled)
    recordRun("ses-b", from: 1, to: 0)
    await model.refresh()
    #expect(rows == ["ses-a", "ses-b"] && model.isSettled)
    model.popoverOpened()
    #expect(!model.isSettled)
    await model.refresh()
    #expect(rows == ["ses-b", "ses-a"])
  }

  private func expectAgentWorks(_ works: Bool) {
    #expect(model.agentWorks == works)
    #expect(model.agentWorks == model.list?.rows.contains { $0.state == "Running" })
  }

  @Test func anAgentWorksWhileASessionShowsAsRunning() async {
    recordRun("ses-ended", from: 2, to: 1)
    record("ses-a", .runStarted, hoursAgo: 0)
    #expect(!model.agentWorks)
    await model.refresh()
    expectAgentWorks(true)
    record("ses-a", .runEnded(outcome: .succeeded), hoursAgo: 0)
    await model.refresh()
    expectAgentWorks(false)
  }

  @Test func noAgentWorksWhileASessionWaitsForTheOwner() async {
    record("ses-a", .runStarted, hoursAgo: 0)
    record("ses-a", .ownerAsked(requestID: "request", type: .permission), hoursAgo: 0)
    await model.refresh()
    #expect(model.list?.rows.map(\.state) == ["Needs you"])
    expectAgentWorks(false)
  }

  @Test func theRowsOfAFixedDayReadAsBefore() async {
    let minute: Int64 = 60_000
    func at(_ minutesFromTen: Int64) -> Int64 { tenInTheMorningUTC + minutesFromTen * minute }
    store.recorded.update {
      $0 += [
        Observation(
          id: "a-1", source: .server, at: at(-120), sessionID: "ses-a",
          data: .sessionSeen(SessionFacts(directory: "/work/shop", title: "Fix the total"))),
        Observation(id: "a-2", source: .server, at: at(-20), sessionID: "ses-a", data: .runStarted),
        Observation(id: "a-3", source: .server, at: at(-2), sessionID: "ses-a", data: .runAlive),
        Observation(
          id: "a-sub-1", source: .server, at: at(-20), sessionID: "ses-a-sub",
          data: .sessionSeen(SessionFacts(parentID: "ses-a"))),
        Observation(id: "a-sub-2", source: .server, at: at(-18), sessionID: "ses-a-sub", data: .runStarted),
        Observation(
          id: "a-sub-3", source: .server, at: at(-2), sessionID: "ses-a-sub", data: .runEnded(outcome: .succeeded)),
        Observation(
          id: "b-1", source: .server, at: at(-90), sessionID: "ses-b",
          data: .sessionSeen(SessionFacts(directory: "/work/blog", title: "Write the post"))),
        Observation(id: "b-2", source: .server, at: at(-40), sessionID: "ses-b", data: .runStarted),
        Observation(id: "b-3", source: .server, at: at(-1), sessionID: "ses-b", data: .runAlive),
        Observation(
          id: "b-4", source: .server, at: at(-1), sessionID: "ses-b",
          data: .ownerAsked(requestID: "request-1", type: .permission)),
        Observation(
          id: "c-1", source: .server, at: at(-110), sessionID: "ses-c",
          data: .sessionSeen(SessionFacts(directory: "/work/tools", title: "Tidy the imports"))),
        Observation(id: "c-2", source: .server, at: at(-100), sessionID: "ses-c", data: .runStarted),
        Observation(
          id: "c-3", source: .server, at: at(-50), sessionID: "ses-c", data: .runEnded(outcome: .succeeded)),
        Observation(
          id: "d-1", source: .server, at: at(-80), sessionID: "ses-d",
          data: .sessionSeen(SessionFacts(directory: "/work/app", title: "Rename the module"))),
        Observation(id: "d-2", source: .server, at: at(-70), sessionID: "ses-d", data: .runStarted),
        Observation(
          id: "d-3", source: .server, at: at(-60), sessionID: "ses-d", data: .runEnded(outcome: .failed)),
      ]
    }
    await model.refresh()
    #expect(
      String(describing: model.list?.rows)
        == """
        Optional([TrackerApp.SessionItem(id: "ses-b", title: "Write the post", folder: \
        Optional("blog"), path: Optional("/work/blog"), signal: TrackerApp.SessionSignal.needsOwner, \
        state: "Needs you", work: TrackerApp.WorkTime.total("39m"), isLive: true, bars: [0.0, 0.0, 0.0, \
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.5333333333333333, \
        0.9766666666666666, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, \
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0], subagents: [], events: \
        [TrackerApp.EventItem(id: "b-4", time: "09:59", words: "Asks for your permission", subagentID: \
        nil, subject: nil), TrackerApp.EventItem(id: "b-2", time: "09:20", words: "Agent started", \
        subagentID: nil, subject: nil)]), TrackerApp.SessionItem(id: "ses-a", title: "Fix the total", \
        folder: Optional("shop"), path: Optional("/work/shop"), signal: \
        TrackerApp.SessionSignal.running, state: "Running", work: \
        TrackerApp.WorkTime.counting(fromStartWithoutBreaks: 2026-01-15 09:40:00 +0000), isLive: true, \
        bars: [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, \
        0.0, 0.0, 0.7666666666666666, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, \
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0], subagents: \
        [TrackerApp.SubagentItem(id: "ses-a-sub", title: "Subagent", signal: \
        TrackerApp.SessionSignal.done, state: "Finished 09:58", work: \
        TrackerApp.WorkTime.total("16m"))], events: [TrackerApp.EventItem(id: "a-sub-2", time: "09:42", \
        words: "Subagent started", subagentID: Optional("ses-a-sub"), subject: nil), \
        TrackerApp.EventItem(id: "a-2", time: "09:40", words: "Agent started", subagentID: nil, \
        subject: nil)]), TrackerApp.SessionItem(id: "ses-c", title: "Tidy the imports", folder: \
        Optional("tools"), path: Optional("/work/tools"), signal: TrackerApp.SessionSignal.done, state: \
        "Finished 09:10", work: TrackerApp.WorkTime.total("50m"), isLive: false, bars: [0.0, 0.0, 0.0, \
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.5333333333333333, 1.0, \
        0.5333333333333333, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, \
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0], subagents: [], events: \
        [TrackerApp.EventItem(id: "c-3", time: "09:10", words: "Finished", subagentID: nil, subject: \
        nil), TrackerApp.EventItem(id: "c-2", time: "08:20", words: "Agent started", subagentID: nil, \
        subject: nil)]), TrackerApp.SessionItem(id: "ses-d", title: "Rename the module", folder: \
        Optional("app"), path: Optional("/work/app"), signal: TrackerApp.SessionSignal.done, state: \
        "Failed 09:00", work: TrackerApp.WorkTime.total("10m"), isLive: false, bars: [0.0, 0.0, 0.0, \
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.5333333333333333, 0.0, \
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, \
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0], subagents: [], events: \
        [TrackerApp.EventItem(id: "d-3", time: "09:00", words: "Failed", subagentID: nil, subject: \
        nil), TrackerApp.EventItem(id: "d-2", time: "08:50", words: "Agent started", subagentID: nil, \
        subject: nil)])])
        """
    )
  }
}
