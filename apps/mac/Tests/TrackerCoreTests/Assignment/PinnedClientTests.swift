import Testing
import TrackerCore

@Suite struct PinnedClientTests {
  private static let now: Moment = "12:00"
  private static let shop = Pin(clientID: "client-b", projectID: "shop")

  private func day(pinnedAt moment: Moment = "10:00") -> DayBuilder {
    var day = DayBuilder()
    day.appRuns = [DayBuilder.run(from: "09:00", alive: "12:00")]
    day.pin("client-b", project: "shop", at: moment)
    return day
  }

  private func pin(_ day: DayBuilder, at now: Int64 = now.milliseconds) -> Pin? {
    Assignment.pin(now: now, observations: day.observations, appRuns: day.appRuns)
  }

  @Test func aPinGivesItsClientAndProjectFromItsStart() {
    let start = Moment("10:00").milliseconds
    #expect(pin(day(), at: start - 1) == nil)
    #expect(pin(day(), at: start) == Self.shop)
    #expect(pin(day()) == Self.shop)
  }

  @Test func aPinIsOffFromTheMomentTheAppStopped() {
    let stop: Moment = "11:00"
    var day = day()
    day.appRuns = [DayBuilder.run(from: "09:00", stopped: stop)]
    #expect(pin(day, at: stop.milliseconds - 1) == Self.shop)
    #expect(pin(day, at: stop.milliseconds) == nil)
  }

  @Test func aPinIsOffWhenTheAppGivesNoSignOfLife() {
    var day = day()
    day.appRuns = [DayBuilder.run(from: "09:00", alive: "11:00")]
    #expect(pin(day) == nil)
  }

  @Test func aPinThatStartsExactlyNowIsOnAndALaterOneIsNot() {
    #expect(pin(day(pinnedAt: Self.now)) == Self.shop)
    #expect(pin(day(pinnedAt: Moment(milliseconds: Self.now.milliseconds + 1))) == nil)
  }

  @Test(
    arguments: [(.pinEnded, .manual), (.screenLocked, .presence), (.systemSlept, .presence)]
      as [(ObservationData, ObservationSource)])
  func aPinThatEndsExactlyNowIsNotOnAndOneThatEndsLaterIs(end: ObservationData, source: ObservationSource) {
    var atNow = day()
    atNow.add(end, from: source, at: Self.now)
    #expect(pin(atNow) == nil)
    var later = day()
    later.add(end, from: source, at: Moment(milliseconds: Self.now.milliseconds + 1))
    #expect(pin(later) == Self.shop)
  }

  @Test(
    arguments: [(.screenLocked, .screenUnlocked), (.systemSlept, .systemWoke)] as [(ObservationData, ObservationData)])
  func afterALockOrASleepAPinDoesNotComeBack(end: ObservationData, back: ObservationData) {
    var day = day()
    day.add(end, from: .presence, at: "11:00")
    day.add(back, from: .presence, at: "11:10")
    #expect(pin(day) == nil)
  }

  @Test func afterARestartAPinDoesNotComeBack() {
    var day = day()
    day.appRuns = [DayBuilder.run(from: "09:00", alive: "11:00"), DayBuilder.run(from: "11:01", alive: "12:00")]
    #expect(pin(day) == nil)
  }
}
