import Foundation
import Testing

@testable import TrackerApp

@Suite struct LocalTimeTests {
  private let time = LocalTime(locale: Locale(identifier: "en_GB"), timeZone: .gmt)

  @Test(arguments: [(0, "0s"), (59_999, "59s"), (60_000, "1m"), (3_599_999, "59m"), (4_440_000, "1h 14m")])
  func aDurationIsAsShortAsItGoes(milliseconds: Int64, words: String) {
    #expect(time.duration(milliseconds) == words)
  }

  @Test(arguments: [(0, "0:00"), (376, "6:16"), (3599, "59:59"), (3600, "1:00:00"), (36_005, "10:00:05")])
  func aCounterTellsTheSeconds(seconds: Int, words: String) {
    #expect(time.counter(seconds) == words)
  }
}
