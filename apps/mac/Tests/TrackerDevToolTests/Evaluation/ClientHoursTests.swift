import Foundation
import Testing

@testable import TrackerDevTool

@Suite struct ClientHoursTests {
  private let expected = ClientHours(["2026-01-05": [1: 2, 2: 0.5], "2026-01-06": [1: 1.25]])

  @Test func equalHoursGiveNoDifference() {
    #expect(expected.differences(from: expected).isEmpty)
  }

  @Test func onlyMoreThanATenthOfAnHourIsADifference() {
    let calculated = ClientHours(["2026-01-05": [1: 2.11, 2: 0.41], "2026-01-06": [1: 1.14]])
    #expect(
      calculated.differences(from: expected).map(\.cell) == [
        ClientDay(day: "2026-01-05", client: 1), ClientDay(day: "2026-01-06", client: 1),
      ])
  }

  @Test func aDayMissingOnOneSideIsADifference() {
    let calculated = ClientHours(["2026-01-05": [1: 2, 2: 0.5], "2026-01-07": [2: 3]])
    let differences = calculated.differences(from: expected)
    #expect(
      differences.map(\.cell) == [
        ClientDay(day: "2026-01-06", client: 1), ClientDay(day: "2026-01-07", client: 2),
      ])
    #expect(differences.map(\.calculated) == [0, 3] && differences.map(\.expected) == [1.25, 0])
  }

  @Test func theFormIsThatOfTheIndependentCalculation() throws {
    let file = #"{"2026-01-05": {"1": 2, "2": 0.5}, "2026-01-06": {"1": 1.25}}"#
    let read = try JSONDecoder().decode(ClientHours.self, from: Data(file.utf8))
    #expect(read.cells == expected.cells)
  }
}
