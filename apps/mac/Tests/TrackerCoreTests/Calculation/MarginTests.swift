import Testing
import TrackerCore

/// The largest of the four values, and 60 s more, because an input is stored under the start of its minute.
@Suite struct MarginTests {
  private func margin(_ documents: ConfigDocument...) -> Int {
    let versions = documents.enumerated().map { version($0.offset + 1, $0.element, from: "2026-01-0\($0.offset + 1)") }
    return Calculation.marginSeconds(config: ConfigHistory(versions: versions))
  }

  /// Wait 600 + idle 180.
  @Test func withoutAConfigurationTheDefaultsCount() {
    #expect(margin() == 600 + 180 + 60)
    #expect(margin(document(settings: .attention(wait: 0))) == 840)
  }

  @Test func theReadingLimitCanBeTheLargest() {
    #expect(margin(document(settings: .attention(readingLimit: 3000))) == 3000 + 60)
  }

  @Test func theIdleLimitCountsOnTopOfTheWait() {
    #expect(margin(document(settings: .attention(idle: 3600))) == 600 + 3600 + 60)
    #expect(margin(document(settings: .attention(idle: 3600, wait: 0))) == 600 + 3600 + 60)
  }

  @Test func theWaitLimitOfAClientCanBeTheLargest() {
    let client = client("client-a", terms(attendedWaitLimitSeconds: 7200))
    #expect(margin(document([client])) == 7200 + 180 + 60)
  }

  @Test func everyDayCounts() {
    let long = document(settings: .attention(wait: 5000), [client("client-a", terms(attendedWaitLimitSeconds: 6000))])
    #expect(margin(long, document(settings: .attention(idle: 200))) == 6000 + 200 + 60)
  }

  @Test func anUndoneVersionDoesNotCount() {
    let undone = version(1, document(settings: .attention(wait: 5000)), from: "2026-01-01", undone: true)
    #expect(Calculation.marginSeconds(config: ConfigHistory(versions: [undone])) == 840)
  }

  /// The defaults apply before the first version, so no value of a configuration makes the margin smaller than this.
  @Test func theSignsOfLifeFitInTheMargin() {
    #expect(SignOfLife.timeoutSeconds + 60 <= margin())
  }
}
