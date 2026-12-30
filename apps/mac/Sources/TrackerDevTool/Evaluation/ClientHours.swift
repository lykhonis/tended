import Foundation
import TrackerCore

/// A local day and the number that stands for a client.
struct ClientDay: Hashable, Comparable {
  let day: LocalDay
  let client: Int

  static func < (left: ClientDay, right: ClientDay) -> Bool {
    (left.day, left.client) < (right.day, right.client)
  }
}

struct ClientHours: Equatable {
  struct Difference: Equatable {
    let cell: ClientDay
    let calculated: Double
    let expected: Double
  }

  /// Two cells that are this much apart, or less, count as the same.
  static let tolerance = 0.1

  let cells: [ClientDay: Double]

  var total: Double { cells.values.reduce(0, +) }

  init(cells: [ClientDay: Double]) {
    self.cells = cells
  }

  init(_ days: [LocalDay: [Int: Double]]) {
    cells = Dictionary(
      uniqueKeysWithValues: days.flatMap { day, clients in
        clients.map { (ClientDay(day: day, client: $0.key), $0.value) }
      })
  }

  /// Those of more than the tolerance, in order. A cell that one side does not have counts as no time there.
  func differences(from expected: ClientHours) -> [Difference] {
    Set(cells.keys).union(expected.cells.keys).sorted().compactMap { cell in
      let difference = Difference(
        cell: cell, calculated: cells[cell] ?? 0, expected: expected.cells[cell] ?? 0)
      return abs(difference.calculated - difference.expected) > Self.tolerance ? difference : nil
    }
  }
}

extension ClientHours: Decodable {
  /// An object of days, each with an object of client numbers and hours.
  init(from decoder: any Decoder) throws {
    self.init(try decoder.singleValueContainer().decode([LocalDay: [Int: Double]].self))
  }
}
