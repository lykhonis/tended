enum SlowShare {
  static let ofAHundred = 5

  static func words(_ late: Int, of all: Int, _ kind: String = "readings") -> String {
    "\(late) of \(all) \(kind) ran out of time"
  }

  static func check(_ late: Int, of all: Int, _ kind: String = "readings") throws -> String {
    let most = max(1, all * ofAHundred / 100)
    let words = words(late, of: all, kind)
    guard late <= most else { throw PartStopped(.failed("\(words), and at most \(most) may")) }
    return words
  }
}
