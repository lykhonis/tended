import Foundation
import Testing
import TrackerCore

@testable import TrackerApp

let tenInTheMorningUTC: Int64 = 1_768_471_200_000

@Suite struct SessionListTests {
  private let now = tenInTheMorningUTC

  private func item(
    _ id: String, live: Bool = false, events: Int = 0, subagents: Int = 0, title: String? = nil
  ) throws -> SessionItem {
    func observation(_ number: Int, _ ago: Int64, _ session: String, _ data: ObservationData) -> Observation {
      Observation(id: "\(id)-\(number)", source: .server, at: now - ago * 1000, sessionID: session, data: data)
    }
    let facts = SessionFacts(directory: "/work/shop", title: title)
    var recorded = [observation(0, 140, id, .sessionSeen(facts)), observation(1, 130, id, .runStarted)]
    if !live { recorded.append(observation(2, 100, id, .runEnded(outcome: .succeeded))) }
    recorded += (0..<events).map {
      observation(10 + $0, 90 - Int64($0), id, .promptSent(messageID: "\($0)", automation: false))
    }
    recorded += (0..<subagents).flatMap { number in
      [
        observation(100 + number, 50, "\(id)-sub-\(number)", .sessionSeen(SessionFacts(parentID: id))),
        observation(200 + number, 50, "\(id)-sub-\(number)", .runStarted),
      ]
    }
    let zone = try #require(TimeZone(secondsFromGMT: 0))
    let day = ActivityDay(containing: now, timeZone: zone)
    let session = try #require(
      day.tracked(observations: recorded, imports: [], eventLimit: SessionList.eventsToRead, now: now).sessions.first)
    return SessionItem(session, time: LocalTime(locale: Locale(identifier: "en_GB"), timeZone: zone))
  }

  private func items(_ ids: String..., live: Set<String> = []) throws -> [SessionItem] {
    try ids.map { try item($0, live: live.contains($0)) }
  }

  private func ids(_ list: SessionList) -> [String] { list.rows.map(\.id) }

  @Test func aNewOrderCountsWhenThePopoverOpens() throws {
    var list = SessionList()
    list.replaceRows(by: try items("a", "b", "c"))
    list.replaceRows(by: try items("c", "a", "b", live: ["c"]))
    #expect(ids(list) == ["c", "a", "b"])
  }

  @Test func whileItIsSeenOnlyANewSessionComesFirst() throws {
    var list = SessionList()
    list.replaceRows(by: try items("a", "b", "c", live: ["a"]))
    list.update(try items("new", "c", "a", "b", live: ["new", "c"]), seenFrom: SessionList.Place())
    #expect(ids(list) == ["new", "a", "b", "c"])
    #expect(list.rows[1].isLive == false && list.rows[3].isLive)
  }

  @Test func aSessionBelowTheVisibleOnesComesFirstWhenItGoesLive() throws {
    var list = SessionList()
    list.replaceRows(by: try items("a", "b", "c", "d", "e", "f", "g", live: ["a", "g"]))
    let news = try items("a", "f", "g", "b", "c", "d", "e", live: ["a", "f", "g"])
    list.update(news, seenFrom: SessionList.Place())
    #expect(ids(list) == ["f", "a", "b", "c", "d", "e", "g"])
    list.update(news, seenFrom: SessionList.Place())
    #expect(ids(list) == ["f", "a", "b", "c", "d", "e", "g"])
  }

  @Test(arguments: [SessionList.Place(markedRow: "b"), SessionList.Place(scrolledBy: 10)])
  func withAMarkedRowAndWhileScrolledNoRowMoves(place: SessionList.Place) throws {
    var list = SessionList()
    list.replaceRows(by: try items("a", "b", "c", "d", "e", "f"))
    let news = try items("new", "f", "a", "b", "c", "d", "e", live: ["new", "f"])
    list.update(news, seenFrom: place)
    #expect(ids(list) == ["a", "b", "c", "d", "e", "f", "new"])
    list.update(news, seenFrom: SessionList.Place())
    #expect(ids(list) == ["new", "f", "a", "b", "c", "d", "e"])
  }

  @Test(arguments: [(1, 1), (3, 3), (5, 5), (6, 5), (12, 5)])
  func theListIsAsHighAsItsRowsAndNeverHigherThanFiveClosedOnes(count: Int, visible: Int) throws {
    var list = SessionList()
    list.replaceRows(by: try (0..<count).map { try item("\($0)") })
    #expect(list.height == CGFloat(visible) * Look.Session.closedRow)
    list.toggle("0")
    let open = Look.Session.closedRow + CGFloat(list.lines(of: list.rows[0]).count) * Look.Session.line
    #expect(list.height(of: list.rows[0]) == open + 2 * Look.Session.linesPadding)
    #expect(list.height == min(5 * Look.Session.closedRow, list.contentHeight))
  }

  @Test func whatIsOpenedComesIntoViewAsFarAsNeeded() throws {
    var list = SessionList()
    list.replaceRows(by: try (0..<8).map { try item("\($0)", live: true, events: 9) })
    let row = Look.Session.closedRow
    list.toggle("0")
    #expect(list.offset(showing: "0", from: 0) == 0)
    #expect(list.offset(showing: "0", from: 90) == 0)
    list.toggle("0")
    list.toggle("4")
    let end = 4 * row + list.height(of: list.rows[4])
    #expect(list.offset(showing: "4", from: 0) == end + Look.Session.fade - list.height)
    #expect(list.offset(showing: "2", from: 0) == 0)
    list.toggle("4")
    list.toggle("7")
    #expect(list.offset(showing: "7", from: 0) == list.contentHeight - list.height)
    #expect(list.offset(showing: "gone", from: 30) == 30)
  }

  @Test func theListScrollsInStepWithTheRowThatOpens() throws {
    var list = SessionList()
    list.replaceRows(by: try (0..<5).map { try item("\($0)", live: true, events: 9) })
    let closed = list.contentHeight
    list.toggle("4")
    let wanted = list.contentHeight - list.height
    let opening = Opening(id: "4", offsetBefore: 0, lengthBefore: closed)
    #expect(opening.offset(in: list, at: closed) == 0)
    #expect(opening.offset(in: list, at: (closed + list.contentHeight) / 2) == wanted / 2)
    #expect(opening.offset(in: list, at: list.contentHeight) == wanted)
    for length in stride(from: closed, through: list.contentHeight, by: 1) {
      #expect(opening.offset(in: list, at: length) <= length - list.height + 0.001)
    }
    #expect(!opening.isOver(in: list, at: closed) && opening.isOver(in: list, at: list.contentHeight))
  }

  @MainActor private func openedLast() async throws -> SessionsModel {
    let store = FakeStore()
    let recorded = (0..<5).map { number in
      Observation(
        id: "\(number)", source: .server, at: now - 60_000, sessionID: "session-\(number)", data: .runStarted)
    }
    store.recorded.withLock { $0 = recorded }
    let zone = try #require(TimeZone(secondsFromGMT: 0))
    let model = SessionsModel(
      store: store, activity: RecordingActivity(), now: { [now] in now },
      time: LocalTime(locale: Locale(identifier: "en_GB"), timeZone: zone))
    await model.refresh()
    model.toggle(try #require(model.list?.rows.last).id)
    return model
  }

  @MainActor @Test func aRowThatOpenedIsShownOnceMoreAtTheEnd() async throws {
    let model = try await openedLast()
    let list = try #require(model.list)
    let wanted = list.offset(showing: try #require(list.rows.last).id, from: 0)
    #expect(wanted > 0)
    #expect(model.takeOffsetOnceOpen(at: list.contentHeight - 9) == nil)
    #expect(model.offsetWhileOpening(at: list.contentHeight) == wanted)
    #expect(model.takeOffsetOnceOpen(at: list.contentHeight) == wanted)
    #expect(
      model.offsetWhileOpening(at: list.contentHeight) == nil && model.takeOffsetOnceOpen(at: list.contentHeight) == nil
    )
  }

  @MainActor @Test func theOwnerWhoScrollsOrClosesStopsTheListFromScrolling() async throws {
    let model = try await openedLast()
    model.stopFollowingTheOpening()
    let length = try #require(model.list).contentHeight
    #expect(model.offsetWhileOpening(at: length) == nil && model.takeOffsetOnceOpen(at: length) == nil)
  }

  @Test func anOpenSessionShowsItsSubagentsAndThenItsLastEvents() throws {
    var list = SessionList()
    let busy = try item("a", live: true, events: 6, subagents: 5)
    list.replaceRows(by: [busy])
    let lines = list.lines(of: busy)
    #expect(lines.count == SessionList.maxLines)
    #expect(lines.prefix(SessionList.maxSubagentLines).allSatisfy { if case .subagent = $0 { true } else { false } })
    #expect(lines.dropFirst(SessionList.maxSubagentLines).allSatisfy { if case .event = $0 { true } else { false } })
    let started = lines.compactMap { if case .event(let event) = $0 { event.subagentID } else { nil } }
    #expect(started.count == 2 && !lines.contains { line in started.contains(line.id) })
  }

  @Test func anOpenSessionAboveTheMarkedRowKeepsItsHeight() throws {
    var list = SessionList()
    let quiet = try item("a", live: true, events: 1)
    let busy = try item("a", live: true, events: 4, subagents: 1)
    list.replaceRows(by: try [quiet, item("b", live: true)])
    list.toggle("a")
    let before = list.lines(of: quiet).count
    let news = try [busy, item("b", live: true)]
    list.update(news, seenFrom: SessionList.Place(markedRow: "b"))
    #expect(list.lines(of: busy).count == before)
    list.update(news, seenFrom: SessionList.Place(scrolledBy: Look.Session.closedRow + list.height(of: busy)))
    #expect(list.lines(of: busy).count == before)
    list.update(news, seenFrom: SessionList.Place(markedRow: "a"))
    #expect(list.lines(of: busy).count > before)
  }

  @Test func aSessionTellsInWordsWhatItIs() throws {
    let live = try item("a", live: true, title: "Fix\nthe   total")
    #expect(live.title == "Fix the total" && live.folder == "shop" && live.path == "/work/shop")
    #expect(live.state == "Running" && live.signal == .running)
    #expect(live.work == .counting(fromStartWithoutBreaks: Date(timeIntervalSince1970: Double(now) / 1000 - 130)))
    let done = try item("b", title: " ")
    #expect(done.title == "Untitled session" && done.state == "Finished 09:58" && done.work == .total("30s"))
    #expect(done.bars.filter { $0 > 0 }.count == 1 && done.bars[19] > 0)
  }
}
