import Testing
import TrackerCore

@Suite struct SnapshotContentTests {
  private static func snapshot(
    _ id: String = "report-1", client: String = "client-a", from start: LocalDay = "2026-01-05",
    to end: LocalDay = "2026-01-09", attention: String = "1", at moment: Int64 = 1
  ) -> ReportSnapshot {
    ReportSnapshot(
      id: id, clientID: client, startDay: start, endDay: end, lines: [SampleBilling.line(attention: attention)],
      createdAt: moment)
  }

  @Test(arguments: [
    snapshot(client: "client-b"), snapshot(from: "2026-01-04"), snapshot(to: "2026-01-10"), snapshot(attention: "2"),
  ])
  func anotherClientDayOrLineIsOtherContent(other: ReportSnapshot) {
    #expect(!Self.snapshot().hasSameContent(as: other))
    #expect(!other.hasSameContent(as: Self.snapshot()))
  }

  @Test(arguments: [snapshot(), snapshot("report-2"), snapshot(at: 2)])
  func theIdentifierAndTheMomentAreNoContent(other: ReportSnapshot) {
    #expect(Self.snapshot().hasSameContent(as: other))
  }
}
