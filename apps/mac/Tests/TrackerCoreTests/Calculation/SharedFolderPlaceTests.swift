import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct SharedFolderPlaceTests {
  private static let file = """
    version: 1
    clients:
      - id: client-a
        name: "Client A"
        folders:
          - path: /work/a
      - id: client-b
        name: "Client B"
    sharedFolders:
      - path: /work/a/shared
    """

  private func day() throws -> DayBuilder {
    var day = DayBuilder()
    let document = try readDocument(SampleYAML.tree(Self.file))
    day.config = ConfigHistory(versions: [version(1, document, from: "2026-01-01")])
    day.seen("ses-shared", folder: "/work/a/shared/app", at: "08:00")
    day.seen("ses-other", folder: "/elsewhere", at: "08:00")
    return day
  }

  private func time(_ attention: Int, _ agent: Int) -> UnassignedTime {
    UnassignedTime(attentionSeconds: attention, agentSeconds: agent)
  }

  @Test func theTimeOfASharedFolderStandsBeforeAFolderWithoutARuleThatHasMore() throws {
    var day = try day()
    day.prompt("ses-shared", at: "10:00")
    day.agentRun("ses-shared", from: "10:00", until: "10:10")
    day.agentRun("ses-other", from: "11:00", until: "11:40")
    let result = day.result()
    let places = result.places.flatMap(\.places)
    #expect(places.map(\.place) == [.sharedFolder("/work/a/shared/app"), .folder("/elsewhere")])
    #expect(places.map(\.time) == [time(0, 600), time(0, 2400)])
    #expect(result.unassigned.map(\.time) == [time(0, 3000)])
    #expect(result.lines.isEmpty)
  }

  @Test func withAClientPinnedTheTurnIsInNoPlace() throws {
    var day = try day()
    day.pin("client-b", at: "10:00")
    day.prompt("ses-shared", at: "10:00")
    day.agentRun("ses-shared", from: "10:00", until: "10:10")
    day.add(.pinEnded, from: .manual, at: "10:30")
    let result = day.result()
    #expect(result.places.isEmpty)
    #expect(result.unassigned.isEmpty)
    #expect(result.lines.map(\.clientID) == ["client-b"])
  }

  @Test func theWaitingTurnOfTheFixtureDayIsUnassignedAndOnNoLine() throws {
    let input = try JSONDecoder().decode(
      CalculationInput.self, from: Data(contentsOf: Fixtures.url("days/shared-folder.json")))
    let result = Calculation.run(input)
    #expect(result.unassigned == [UnassignedDay(day: "2026-01-05", time: time(720, 1800))])
    let places = result.places.flatMap(\.places)
    #expect(places.map(\.place) == [.sharedFolder("/work/a/shared/library")])
    #expect(places.flatMap(\.sessions).map(\.sessionID) == ["ses-waiting"])
    let billed = result.lines.flatMap(\.segments).flatMap(\.projectShares).flatMap(\.sessionIDs)
    #expect(Set(billed) == ["ses-pinned", "ses-split"])
    #expect(result.lines.map { $0.attentionHours + $0.agentHours } == [decimal("0.5"), decimal("1")])
    #expect(result.sessions.allSatisfy { $0.title == nil })
  }
}
