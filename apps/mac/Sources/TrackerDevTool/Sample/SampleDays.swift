import Foundation
import TrackerCore

/// Seven invented days that end at `now`: five days of work, one of them with an evening without the app, a day off,
/// and today, on which the work goes on.
struct SampleDays {
  private static let dayOff = 2
  private static let pinDay = 1
  private static let longRunDay = 3
  private static let correctedDay = 4
  private static let eveningDay = 4
  private static let automationDay = 0

  private static let site = "/Users/example/work/client-a/site"
  private static let ofA = "/Users/example/work/client-a"
  private static let ofB = "/Users/example/work/client-b"
  private static let withoutRule = "/Users/example/work/tools"

  let appRuns: [AppRun]
  let observations: [Observation]
  let corrections: [Correction]
  let hasClients: Bool

  /// The local days, the earliest first.
  static func days(endingAt now: Int64, timeZone: String) -> [LocalDay] {
    let zones = ZoneHistory(changes: [ZoneChange(at: 0, identifier: timeZone)])
    return (0..<6).reduce(into: [zones.day(at: now)]) { days, _ in
      guard let start = zones.range(of: days[0]).first?.start else { return }
      days.insert(zones.day(at: start - 1), at: 0)
    }
  }

  init(now: Int64, timeZone: String, withoutClients: Bool = false) {
    let zones = ZoneHistory(changes: [ZoneChange(at: 0, identifier: timeZone)])
    let starts = Self.days(endingAt: now, timeZone: timeZone).compactMap { zones.range(of: $0).first?.start }
    var recorder = SampleRecorder()
    var appRuns: [AppRun] = []
    var corrections: [Correction] = []
    for (day, start) in starts.dropLast().enumerated() where day != Self.dayOff {
      let work = WorkDay(number: day, start: start)
      appRuns.append(work.appRun)
      recorder.add(.timezoneChanged(identifier: timeZone), from: .presence, at: work.appRun.startedAt)
      work.record(in: &recorder)
      corrections += day == Self.correctedDay ? work.corrections : []
    }
    appRuns.append(Self.recordToday(until: now, timeZone: timeZone, in: &recorder))
    let pinKinds: Set<ObservationKind> = [.pinStarted, .pinEnded]
    hasClients = !withoutClients
    self.appRuns = appRuns
    self.corrections = hasClients ? corrections : []
    observations =
      hasClients ? recorder.observations : recorder.observations.filter { !pinKinds.contains($0.data.kind) }
  }

  private struct WorkDay {
    let number: Int
    let start: Int64

    /// Each day is a little different.
    private func at(_ hour: Int64, _ minute: Int64) -> Int64 {
      start + (hour * 60 + minute + Int64(number) * 2) * SampleRecorder.minute
    }

    private func session(_ name: String, _ folder: String, _ title: String) -> SampleRecorder.Session {
      SampleRecorder.Session(id: "sample-session-\(number)-\(name)", folder: folder, title: title)
    }

    private var tools: SampleRecorder.Session { session("tools", withoutRule, "Tidy up the build scripts") }

    var appRun: AppRun {
      AppRun(startedAt: at(8, 55), lastAliveAt: at(18, 0), stoppedAt: at(18, 0))
    }

    /// The work without a rule was for a client, and so was a call away from the terminal.
    var corrections: [Correction] {
      [
        Correction(
          id: "sample-correction-session", kind: .assign, sessionID: tools.id, startAt: nil, endAt: nil,
          clientID: "client-b", projectID: nil, createdAt: at(17, 55), revertedAt: nil),
        Correction(
          id: "sample-correction-call", kind: .assign, sessionID: nil, startAt: at(15, 45), endAt: at(16, 0),
          clientID: "client-a", projectID: nil, createdAt: at(17, 56), revertedAt: nil),
      ]
    }

    func record(in recorder: inout SampleRecorder) {
      let page = session("page", site, "Build the pricing page")
      let research = SampleRecorder.Session(
        id: "sample-session-\(number)-research", folder: site, title: "Compare price tables", parentID: page.id)
      let letter = session("letter", ofA, "Draft the newsletter")
      let stock = session("stock", ofB, "Repair the stock import")
      let orders = session("orders", ofB, "Export the orders")

      for (session, opened) in [(page, at(9, 1)), (letter, at(10, 31)), (stock, at(11, 16)), (tools, at(12, 51))] {
        recorder.open(session, at: opened)
      }
      recorder.prompt(page, at: at(9, 2), minutes: 12)
      recorder.prompt(page, at: at(9, 20), minutes: 9)
      recorder.open(research, at: at(9, 21))
      recorder.prompt(research, at: at(9, 21), minutes: 5)
      recorder.prompt(letter, at: at(10, 32), minutes: 18)
      recorder.prompt(stock, at: at(11, 17), minutes: 23)
      recorder.prompt(tools, at: at(12, 52), minutes: 13)
      recorder.prompt(stock, at: at(13, 25), minutes: number == longRunDay ? 158 : 20)
      recorder.prompt(page, at: at(14, 35), minutes: 15)
      recorder.prompt(page, at: at(15, 10), minutes: 30)
      recorder.prompt(page, at: at(16, 5), minutes: 10)
      recorder.open(orders, at: at(17, 1))
      recorder.prompt(orders, at: at(17, 2), minutes: 25)

      let shown: [(SampleRecorder.Session?, Int64)] = [
        (page, at(9, 0)), (letter, at(10, 30)), (stock, at(11, 15)), (tools, at(12, 50)), (stock, at(13, 20)),
        (page, at(13, 40)), (nil, at(15, 45)), (page, at(16, 0)), (orders, at(17, 0)),
      ]
      for ((session, from), to) in zip(shown, shown.dropFirst().map(\.1) + [at(17, 50)]) {
        recorder.look(at: session, from: from, to: to)
      }
      recorder.closeTerminal(at: at(17, 50))

      // Two minutes without input still count as presence, and a quarter of an hour does not.
      recorder.input(from: at(8, 58), to: at(9, 30))
      recorder.input(from: at(9, 31), to: at(10, 36))
      recorder.input(from: at(10, 51), to: at(12, 0))
      recorder.add(.screenLocked, from: .presence, at: at(12, 1))
      recorder.add(.screenUnlocked, from: .presence, at: at(12, 45))
      recorder.input(from: at(12, 45), to: at(15, 12))
      recorder.input(from: at(15, 38), to: at(17, 52))

      if number == automationDay {
        let nightly = session("nightly", ofB, "Check the backups")
        recorder.open(nightly, at: at(10, 0))
        recorder.prompt(nightly, at: at(10, 0), minutes: 12, automation: true)
      }
      if number == pinDay {
        recorder.add(.pinStarted(clientID: "client-b", projectID: nil), from: .manual, at: at(16, 3))
        recorder.add(.pinEnded, from: .manual, at: at(16, 30))
      }
      if number == eveningDay {
        recorder.prompt(orders, at: at(20, 0), minutes: 6)
        recorder.prompt(orders, at: at(20, 14), minutes: 11)
      }
    }
  }

  /// The last fifty minutes: first for one client, then for the other, whose agent is still at work.
  private static func recordToday(until now: Int64, timeZone: String, in recorder: inout SampleRecorder) -> AppRun {
    func ago(_ minutes: Int64) -> Int64 { now - minutes * SampleRecorder.minute }
    let labels = SampleRecorder.Session(id: "sample-session-today-labels", folder: ofB, title: "Print the labels")
    let search = SampleRecorder.Session(id: "sample-session-today-search", folder: site, title: "Add a search field")

    recorder.add(.timezoneChanged(identifier: timeZone), from: .presence, at: ago(50))
    recorder.open(labels, at: ago(48))
    recorder.prompt(labels, at: ago(47), minutes: 9)
    recorder.open(search, at: ago(30))
    recorder.prompt(search, at: ago(29), minutes: 14)
    recorder.prompt(search, at: ago(8), minutes: nil, openUntil: now)
    recorder.look(at: labels, from: ago(49), to: ago(31))
    recorder.look(at: search, from: ago(31), to: now)
    recorder.input(from: ago(50), to: now)
    return AppRun(startedAt: ago(50), lastAliveAt: now, stoppedAt: nil)
  }
}
