import Foundation
import Synchronization
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerDevTool

private final class CountingOpencode: OpencodeRunning, Sendable {
  let calls = Mutex(0)

  func run(_ arguments: [String]) async throws -> CommandOutput {
    calls.withLock { $0 += 1 }
    throw OpencodeError.notFound
  }

  func version() async throws -> String { throw OpencodeError.notFound }
  func configDirectory() async throws -> String { throw OpencodeError.notFound }
}

@Suite struct HistoryEvaluationTests {
  private let folder: TemporaryFolder

  init() throws {
    folder = try TemporaryFolder(prefix: "tracker-dev-tool")
  }

  private func evaluate(
    _ sessions: [SampleHistory.Session], mapping: [String: Int], expected: ClientHours = ClientHours([:]),
    failures: [String: SampleHistory.StepsFailure] = [:], to lastDay: LocalDay = "2026-01-06"
  ) async throws -> Evaluation {
    let evaluation = try HistoryEvaluation(
      databasePath: "\(folder.path)/tracker.sqlite", opencode: SampleHistory(sessions: sessions, failures: failures),
      timeZone: "Europe/Berlin", now: { SampleHistory.at("12:00", day: "2026-02-01") })
    return try await evaluation.run(from: "2026-01-05", to: lastDay, mapping: mapping, expected: expected)
  }

  private static let session = SampleHistory.Session(
    id: "ses_a",
    messages: [
      .init(type: "user", at: SampleHistory.at("10:00")), .init(type: "idle", at: SampleHistory.at("10:20")),
    ])

  @Test func hoursAreCountedForTheClientOfTheMapping() async throws {
    let evaluation = try await evaluate([Self.session], mapping: ["ses_a": 7])
    let hours = try #require(evaluation.calculated.cells[ClientDay(day: "2026-01-05", client: 7)])
    #expect(evaluation.calculated.cells.count == 1)
    #expect(abs(hours - 20.0 / 60) < 0.0001)
    #expect(abs(evaluation.time.attendedWait - 15.0 / 60) < 0.0001)
    #expect(abs(evaluation.time.attention + evaluation.time.agent - 5.0 / 60) < 0.0001)
  }

  @Test func aSessionWithoutAClientHasNoHours() async throws {
    let other = SampleHistory.Session(
      id: "ses_b", messages: [.init(type: "user", at: SampleHistory.at("15:00"))])
    let evaluation = try await evaluate([Self.session, other], mapping: ["ses_a": 1])
    #expect(evaluation.calculated.cells.keys.map(\.client) == [1])
    #expect(evaluation.importedSessions == 2)
    #expect(evaluation.ownerPrompts == 2 && evaluation.mappedOwnerPrompts == 1)
  }

  /// The run goes on for 30 minutes, and the owner turns to other work after 5.
  @Test func aPromptWithoutAClientEndsTheWaitAndNotTheTimeOfTheAgent() async throws {
    let start = SampleHistory.at("10:00")
    let run = SampleHistory.Session(
      id: "ses_a", messages: [.init(type: "user", at: start), .init(type: "idle", at: start + 1_800_000)])
    let other = SampleHistory.Session(
      id: "ses_other",
      messages: [.init(type: "user", at: start + 300_000), .init(type: "idle", at: start + 360_000)])
    let evaluation = try await evaluate([run, other], mapping: ["ses_a": 1])
    let hours = try #require(evaluation.calculated.cells[ClientDay(day: "2026-01-05", client: 1)])
    #expect(evaluation.calculated.cells.count == 1)
    #expect(abs(hours - 30.0 / 60) < 0.0001)
    #expect(evaluation.time.attention == 0)
    #expect(abs(evaluation.time.attendedWait - 5.0 / 60) < 0.0001)
    #expect(abs(evaluation.time.agent - 25.0 / 60) < 0.0001)
  }

  @Test func promptsOfAnAutomationAndOfASubagentAreNotTheOwners() async throws {
    let start = SampleHistory.at("10:00")
    let automation = SampleHistory.Session(
      id: "ses_auto",
      messages: [.init(type: "user", at: start, isAutomation: true), .init(type: "idle", at: start + 60_000)])
    let subagent = SampleHistory.Session(
      id: "ses_sub", parentID: "ses_a",
      messages: [.init(type: "user", at: start + 1000), .init(type: "idle", at: start + 60_000)])
    let evaluation = try await evaluate([Self.session, automation, subagent], mapping: ["ses_a": 1, "ses_auto": 1])
    #expect(evaluation.ownerPrompts == 1 && evaluation.mappedOwnerPrompts == 1)
  }

  /// In GMT it is still the day before.
  @Test func aPromptJustAfterMidnightCountsOnItsLocalDay() async throws {
    let early = SampleHistory.at("00:30", day: "2026-01-06")
    let session = SampleHistory.Session(
      id: "ses_a", messages: [.init(type: "user", at: early), .init(type: "idle", at: early + 60_000)])
    let evaluation = try await evaluate([session], mapping: ["ses_a": 1])
    #expect(evaluation.calculated.cells.keys.map(\.day) == ["2026-01-06"])
  }

  @Test func theLastDayIsPartOfTheRangeAndTheNextIsNot() async throws {
    let sessions = ["2026-01-04", "2026-01-05", "2026-01-06", "2026-01-07"].map { day in
      let at = SampleHistory.at("10:00", day: day)
      return SampleHistory.Session(
        id: "ses_\(day)", messages: [.init(type: "user", at: at), .init(type: "idle", at: at + 60_000)])
    }
    let mapping = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, 1) })
    let evaluation = try await evaluate(sessions, mapping: mapping)
    #expect(evaluation.calculated.cells.keys.map(\.day).sorted() == ["2026-01-05", "2026-01-06"])
    #expect(evaluation.ownerPrompts == 2)
  }

  /// A run whose end opencode never wrote goes on until the next one, and counts up to the run limit of two hours.
  @Test func aPromptAfterARunWithoutAnEndIsCountedWithTheHoursOfTheRun() async throws {
    let died = SampleHistory.Session(
      id: "ses_died",
      messages: [
        .init(type: "user", at: SampleHistory.at("11:00")),
        .init(type: "assistant", at: SampleHistory.at("11:00"), completed: SampleHistory.at("11:05")),
        .init(type: "assistant", at: SampleHistory.at("11:05")),
        .init(type: "user", at: SampleHistory.at("15:00")), .init(type: "idle", at: SampleHistory.at("15:04")),
      ])
    let evaluation = try await evaluate([Self.session, died], mapping: ["ses_a": 1, "ses_died": 1])
    #expect(evaluation.openRuns == OpenRuns(prompts: 1, runs: 1, hours: 2))
    #expect(evaluation.silentRuns == OpenRuns(prompts: 1, runs: 1, hours: 2))
  }

  @Test func aPromptWhileTheAgentWorksFollowsNoSilence() async throws {
    let start = SampleHistory.at("11:00")
    let busy = SampleHistory.Session(
      id: "ses_busy",
      messages: [
        .init(type: "user", at: start),
        .init(type: "assistant", at: start, completed: start + 1_500_000),
        .init(type: "user", at: start + 1_200_000), .init(type: "user", at: start + 1_650_000),
        .init(type: "idle", at: start + 1_800_000),
      ])
    let evaluation = try await evaluate([busy], mapping: ["ses_busy": 1])
    #expect(evaluation.openRuns == OpenRuns(prompts: 2, runs: 1, hours: 0.5))
    #expect(evaluation.silentRuns == OpenRuns(prompts: 0, runs: 0, hours: 0))
  }

  @Test func openRunsOfSessionsWithoutAClientAreNotCounted() async throws {
    let start = SampleHistory.at("11:00")
    let messages = [0, 3_600_000].map { SampleHistory.Message(type: "user", at: start + $0) }
    let sessions = [
      SampleHistory.Session(id: "ses_other", messages: messages),
      SampleHistory.Session(id: "ses_sub", parentID: "ses_a", messages: messages),
    ]
    let evaluation = try await evaluate([Self.session] + sessions, mapping: ["ses_a": 1])
    #expect(evaluation.silentRuns.prompts == 1 && evaluation.silentRuns.hours == 1)
  }

  @Test(arguments: [SampleHistory.StepsFailure.command, .repeatedCursor])
  func aSessionWhoseStepsCannotBeReadIsLeftOutOfTheCountOnly(failure: SampleHistory.StepsFailure) async throws {
    let start = SampleHistory.at("11:00")
    let sessions = ["ses_a", "ses_b"].map { id in
      SampleHistory.Session(id: id, messages: [0, 3_600_000].map { .init(type: "user", at: start + $0) })
    }
    let evaluation = try await evaluate(sessions, mapping: ["ses_a": 1, "ses_b": 2], failures: ["ses_a": failure])
    #expect(evaluation.calculated.cells.count == 2 && evaluation.openRuns.prompts == 2)
    #expect(evaluation.silentRuns == OpenRuns(prompts: 1, runs: 1, hours: 1))
    #expect(evaluation.text.contains("Sessions left out of that count, because their steps could not be read: 1"))
  }

  @Test func theTextHasFiguresAndNoTitleAndNoPath() async throws {
    let expected = ClientHours(["2026-01-05": [3: 1.5]])
    let text = try await evaluate([Self.session], mapping: ["ses_a": 3], expected: expected).text
    #expect(text.contains("2026-01-05  client 3  calculated 0.33 h  expected 1.50 h"))
    #expect(text.contains("Cells that differ by more than 0.1 h: 1"))
    #expect(text.contains("Prompts sent while the run before them had no end: 0, in 0 runs counted with 0.00 h"))
    for secret in [SampleHistory.title, SampleHistory.folder, "secret-client", "ses_a", folder.path, "/"] {
      #expect(!text.contains(secret))
    }
  }

  @Test func theSpreadOfTheAgentsIsPrintedBetweenTheCellsThatDifferAndTheCells() async throws {
    let expected = ClientHours(["2026-01-05": [3: 1.5]])
    let text = try await evaluate([Self.session], mapping: ["ses_a": 3], expected: expected).text
    let spread = [
      "Runs left out of the next lines, because a prompt came while they had no end: 0, with 0.00 h of agent time",
      "Half hours with agent work: 1 on 1 days",
      "Agent minutes in such a half hour: half are at most 20, nine in ten at most 20, the most 20",
      "With the runs left out counted too: nine in ten at most 20, the most 20",
      "Sessions at work in such a half hour: half are at most 1, nine in ten at most 1, the most 1",
      "Half hours with more than 30, 60, 90 and 120 agent minutes: 0, 0, 0 and 0",
      "Runs that go on over a local midnight: 0, with 0.00 h after it",
    ].map { $0 + "\n" }.joined()
    #expect(
      text.contains(
        "Cells that differ by more than 0.1 h: 1\n" + spread
          + "2026-01-05  client 3  calculated 0.33 h  expected 1.50 h\n"))
  }

  @Test func aRunLeftOpenByAPromptIsCountedOnlyInTheFirstLine() async throws {
    let session = SampleHistory.Session(
      id: "ses_open",
      messages: [
        .init(type: "user", at: SampleHistory.at("10:00")), .init(type: "user", at: SampleHistory.at("15:00")),
      ])
    let text = try await evaluate([session], mapping: ["ses_open": 1]).text
    #expect(
      text.contains(
        "Runs left out of the next lines, because a prompt came while they had no end: 1, with "))
    #expect(text.contains("Half hours with agent work: 0 on 0 days\n"))
  }

  @Test func aTimeZoneThatDoesNotExistIsRefusedBeforeAnythingIsImported() async throws {
    let opencode = CountingOpencode()
    let evaluation = try HistoryEvaluation(
      databasePath: "\(folder.path)/tracker.sqlite", opencode: opencode, timeZone: "Nowhere/Nowhere",
      now: { SampleHistory.at("12:00", day: "2026-02-01") })
    await #expect(throws: UnknownTimeZone.self) {
      try await evaluation.run(from: "2026-01-05", to: "2026-01-06", mapping: ["ses_a": 1], expected: ClientHours([:]))
    }
    #expect(opencode.calls.withLock { $0 } == 0)
  }

  @Test(arguments: [
    "/Users/example/tracker.sqlite", "tracker.sqlite", ":memory:", "\(NSHomeDirectory())/tracker.sqlite",
  ])
  func aDatabaseOutsideATemporaryFolderIsRefused(path: String) {
    #expect(throws: RefusedDatabase()) {
      try HistoryEvaluation(
        databasePath: path, opencode: SampleHistory(sessions: []), timeZone: "Europe/Berlin", now: { 0 })
    }
  }

  @Test func aLinkOutOfTheTemporaryFolderIsRefused() throws {
    let link = "\(folder.path)/elsewhere"
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: NSHomeDirectory())
    for path in ["\(link)/tracker.sqlite", "\(folder.path)/../../../../tracker.sqlite"] {
      #expect(throws: RefusedDatabase()) {
        try HistoryEvaluation(
          databasePath: path, opencode: SampleHistory(sessions: []), timeZone: "Europe/Berlin", now: { 0 })
      }
    }
  }
}
