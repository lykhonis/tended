import CoreGraphics
import Observation

// One by one: the type `Observation` would hide the module `@Observable` needs.
import struct TrackerCore.ActivityDay
import struct TrackerCore.LiveSession
import enum TrackerCore.ObservationKind
import struct TrackerCore.ObservationQuery
import protocol TrackerCore.ObservationStoring

@MainActor @Observable
final class SessionsModel {
  private(set) var list: SessionList?
  private(set) var firstReadFailure: String?
  private(set) var isSettled = false
  private(set) var marked: String?

  @ObservationIgnored private var lastMarked: String?
  @ObservationIgnored private(set) var offset: CGFloat = 0
  @ObservationIgnored private var opening: Opening?
  private var wasReadSinceOpening = false
  private let store: any ObservationStoring
  private let activity: RecordingActivity
  private let now: @Sendable () -> Int64
  private let time: LocalTime
  private let reads = OneByOne()

  init(
    store: any ObservationStoring, activity: RecordingActivity, now: @escaping @Sendable () -> Int64,
    time: LocalTime = LocalTime()
  ) {
    self.store = store
    self.activity = activity
    self.now = now
    self.time = time
  }

  var agentWorks: Bool { list?.rows.contains { $0.signal == .running } ?? false }

  func popoverOpened() {
    (marked, lastMarked, offset) = (nil, nil, 0)
    (wasReadSinceOpening, isSettled) = (false, false)
  }

  func refresh(while isWanted: @escaping @MainActor () -> Bool = { true }) async {
    await reads.run { if isWanted() { await self.read() } }
  }

  func toggle(_ id: String) {
    guard var list else { return }
    let length = list.contentHeight
    list.toggle(id)
    opening = list.open.contains(id) ? Opening(id: id, offsetBefore: offset, lengthBefore: length) : nil
    isSettled = true
    self.list = list
  }

  func offsetWhileOpening(at length: CGFloat) -> CGFloat? {
    guard let opening, let list else { return nil }
    return opening.offset(in: list, at: length)
  }

  func takeOffsetOnceOpen(at length: CGFloat) -> CGFloat? {
    guard let opening, let list, opening.isOver(in: list, at: length) else { return nil }
    self.opening = nil
    return opening.offset(in: list, at: length)
  }

  func stopFollowingTheOpening() { opening = nil }

  func scrolled(to offset: CGFloat) { self.offset = offset }

  func mark(_ id: String?) {
    marked = id
    if let id { lastMarked = id }
  }

  func markForFocus() {
    guard marked == nil, let rows = list?.rows else { return }
    mark(rows.first { $0.id == lastMarked }?.id ?? rows.first?.id)
  }

  func moveMark(by step: Int) {
    guard let ids = list?.rows.map(\.id) else { return }
    let next = marked.flatMap(ids.firstIndex).map { $0 + step } ?? (step > 0 ? 0 : ids.count - 1)
    if ids.indices.contains(next) { mark(ids[next]) }
  }

  private func read() async {
    isSettled = wasReadSinceOpening
    let read = await Blocking.run { [store, now, time] in
      Result { try Self.items(store, now: now(), time: time) }
    }
    activity.report(.sessions, read.map { _ in })
    guard case .success(let items) = read else {
      if list == nil { firstReadFailure = RecordingActivity.text(.sessions) }
      return
    }
    firstReadFailure = nil
    var list = list ?? SessionList()
    if wasReadSinceOpening {
      list.update(items, seenFrom: SessionList.Place(markedRow: marked, scrolledBy: offset))
    } else {
      list.replaceRows(by: items)
    }
    if list != self.list { self.list = list }
    wasReadSinceOpening = true
  }

  private nonisolated static func items(
    _ store: any ObservationStoring, now: Int64, time: LocalTime
  ) throws -> [SessionItem] {
    let day = ActivityDay(containing: now, timeZone: time.timeZone)
    let kinds = LiveSession.kinds.subtracting([.sessionSeen])
    let today = try store.observations(ObservationQuery(range: day.range, kinds: Set(kinds.map(\.rawValue))))
    // A session that goes on today can have told its title and its folder on an earlier day.
    let facts = try store.observations(
      ObservationQuery(
        kinds: [ObservationKind.sessionSeen.rawValue], sessionIDs: Set(today.compactMap(\.sessionID))))
    return day.tracked(observations: facts + today, imports: [], eventLimit: SessionList.eventsToRead, now: now)
      .sessions.map { SessionItem($0, time: time) }
  }
}
