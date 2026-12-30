import CoreGraphics

struct SessionList: Equatable {
  struct Place: Equatable {
    var markedRow: String?
    var scrolledBy: CGFloat = 0

    fileprivate var isScrolled: Bool { scrolledBy >= 1 }
    fileprivate var letsRowsMove: Bool { markedRow == nil && !isScrolled }
  }

  static let maxVisibleRows = 5
  static let maxLines = 7
  static let maxSubagentLines = 3
  static let eventsToRead = maxLines + maxSubagentLines

  private(set) var rows: [SessionItem] = []
  private(set) var open: Set<String> = []
  private var keptLineCounts: [String: Int] = [:]
  private var waitingToComeFirst: Set<String> = []

  mutating func replaceRows(by items: [SessionItem]) {
    (rows, keptLineCounts, waitingToComeFirst) = (items, [:], [])
  }

  mutating func update(_ items: [SessionItem], seenFrom place: Place) {
    keepLineCounts(above: place)
    let before = Dictionary(rows.map { ($0.id, $0.signal) }, uniquingKeysWith: { $1 })
    let found = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
    let moreUrgent = items.filter { item in before[item.id].map(item.signal.isMoreUrgent) ?? true }
    waitingToComeFirst.formUnion(moreUrgent.map(\.id))
    let isSeen = Set(rows.filter { (top(of: $0.id) ?? 0) < height }.map(\.id))
    var kept = rows.compactMap { found[$0.id] }
    if place.letsRowsMove {
      let first = items.filter { waitingToComeFirst.contains($0.id) && !isSeen.contains($0.id) }
      let moved = Set(first.map(\.id))
      kept = first + kept.filter { !moved.contains($0.id) }
      waitingToComeFirst = []
    } else {
      kept += items.filter { before[$0.id] == nil }
    }
    rows = kept
  }

  mutating func toggle(_ id: String) {
    if open.remove(id) == nil { open.insert(id) }
    keptLineCounts[id] = nil
  }

  private mutating func keepLineCounts(above place: Place) {
    let firstSeen = place.isScrolled ? rows.last { (top(of: $0.id) ?? 0) <= place.scrolledBy }?.id : nil
    let above = (place.markedRow ?? firstSeen).map { id in rows.prefix { $0.id != id } } ?? []
    keptLineCounts = Dictionary(
      uniqueKeysWithValues: above.filter { open.contains($0.id) }.map { ($0.id, lines(of: $0).count) })
  }

  func lines(of item: SessionItem) -> [SessionLine] {
    let limit = keptLineCounts[item.id] ?? Self.maxLines
    let subagents = item.subagents.prefix(min(limit, Self.maxSubagentLines))
    let shown = Set(subagents.map(\.id))
    let eventsNotTold = item.events.filter { event in !(event.subagentID.map(shown.contains) ?? false) }
    return subagents.map(SessionLine.subagent)
      + eventsNotTold.prefix(limit - subagents.count).map(SessionLine.event)
  }
}

// Worked out, because measuring every row makes each change of the popover slow.
extension SessionList {
  var height: CGFloat { min(contentHeight, CGFloat(Self.maxVisibleRows) * Look.Session.closedRow) }
  var contentHeight: CGFloat { rows.reduce(0) { $0 + height(of: $1) } }

  func height(of item: SessionItem) -> CGFloat {
    guard open.contains(item.id) else { return Look.Session.closedRow }
    return Look.Session.closedRow + CGFloat(lines(of: item).count) * Look.Session.line + 2 * Look.Session.linesPadding
  }

  func offset(showing id: String, from offset: CGFloat) -> CGFloat {
    guard let top = top(of: id), let item = rows.first(where: { $0.id == id }) else { return offset }
    let highest = top - Look.Session.fade
    let lowest = top + height(of: item) + Look.Session.fade - height
    return max(0, min(contentHeight - height, max(lowest, min(highest, offset))))
  }

  private func top(of id: String) -> CGFloat? {
    guard let index = rows.firstIndex(where: { $0.id == id }) else { return nil }
    return rows[..<index].reduce(0) { $0 + height(of: $1) }
  }
}

// Followed step by step, because the list cannot scroll farther than it is long at the time.
struct Opening: Equatable {
  let id: String
  let offsetBefore: CGFloat
  let lengthBefore: CGFloat

  func offset(in list: SessionList, at length: CGFloat) -> CGFloat {
    let growth = list.contentHeight - lengthBefore
    let part = growth > 0 ? max(0, min(1, (length - lengthBefore) / growth)) : 1
    return offsetBefore + (list.offset(showing: id, from: offsetBefore) - offsetBefore) * part
  }

  func isOver(in list: SessionList, at length: CGFloat) -> Bool { abs(list.contentHeight - length) < 0.5 }
}

enum SessionLine: Equatable, Identifiable {
  case subagent(SubagentItem)
  case event(EventItem)

  var id: String {
    switch self {
    case .subagent(let item): item.id
    case .event(let item): item.id
    }
  }
}
