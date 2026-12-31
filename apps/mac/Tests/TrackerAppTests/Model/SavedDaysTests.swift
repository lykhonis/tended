import Testing
import TrackerCore

@testable import TrackerApp

@Suite struct SavedDaysTests {
  private let snapshots = FakeSnapshots([.init(of: "client-a", from: "2026-01-10", to: "2026-01-15")])

  private func line(_ clientID: String, on day: LocalDay) -> ReportLine {
    ReportLine(
      day: day, clientID: clientID, projectID: nil, attentionSeconds: 0, attendedWaitSeconds: 0, agentSeconds: 0,
      estimatedAttentionSeconds: 0, estimatedAgentSeconds: 0, attentionHours: 0, agentHours: 0, attentionAmount: nil,
      agentAmount: nil, rows: [], sessionTitles: [], segments: [])
  }

  @Test func aLineIsContainedWhenAReportOfItsClientCoversItsDay() async throws {
    let lines = [
      line("client-a", on: "2026-01-09"), line("client-a", on: "2026-01-10"), line("client-a", on: "2026-01-15"),
      line("client-a", on: "2026-01-16"), line("client-b", on: "2026-01-15"),
    ]
    let saved = try await SavedDays.load(for: lines, from: snapshots)
    #expect(lines.map(saved.contains) == [false, true, true, false, false])
  }

  @Test func theStoreIsAskedOnceForEachClientOverTheSpanOfItsDays() async throws {
    let lines = [
      line("client-b", on: "2026-01-20"), line("client-a", on: "2026-01-12"), line("client-a", on: "2026-01-03"),
      line("client-b", on: "2026-01-20"), line("client-a", on: "2026-01-07"),
    ]
    _ = try await SavedDays.load(for: lines, from: snapshots)
    let calls = snapshots.calls.value.sorted { $0.clientID < $1.clientID }
    #expect(
      calls == [
        .init(clientID: "client-a", start: "2026-01-03", end: "2026-01-12", isOnMainThread: false),
        .init(clientID: "client-b", start: "2026-01-20", end: "2026-01-20", isOnMainThread: false),
      ])
  }

  @Test @MainActor func theStoreIsNotAskedOnTheMainThread() async throws {
    _ = try await SavedDays.load(for: [line("client-a", on: "2026-01-12")], from: snapshots)
    #expect(snapshots.calls.value.map(\.isOnMainThread) == [false])
  }

  @Test func withoutLinesTheStoreIsNotAsked() async throws {
    _ = try await SavedDays.load(for: [], from: snapshots)
    #expect(snapshots.calls.value.isEmpty)
  }

  @Test func aStoreThatThrowsMakesTheLoadThrow() async {
    snapshots.failure.value = SampleError("database is locked")
    await #expect(throws: SampleError("database is locked")) {
      try await SavedDays.load(for: [line("client-a", on: "2026-01-12")], from: snapshots)
    }
  }
}
