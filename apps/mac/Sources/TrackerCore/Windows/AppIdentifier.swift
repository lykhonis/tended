enum AppIdentifier {
  static func isSameOrBelow(_ app: String, _ parent: String) -> Bool {
    let lowered = Array(app.lowercased().utf8)
    let entry = Array(parent.lowercased().utf8)
    return !entry.isEmpty && (lowered == entry || isBelow(lowered, entry))
  }

  static func isBelow(_ app: String, _ parent: String) -> Bool {
    let entry = Array(parent.lowercased().utf8)
    return !entry.isEmpty && isBelow(Array(app.lowercased().utf8), entry)
  }

  private static func isBelow(_ app: [UInt8], _ parent: [UInt8]) -> Bool {
    app.count > parent.count && app.starts(with: parent) && app[parent.count] == UInt8(ascii: ".")
  }
}
