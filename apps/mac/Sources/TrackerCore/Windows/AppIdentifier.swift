enum AppIdentifier {
  static func key(_ app: String) -> String { app.lowercased() }

  static func keyAndThoseAbove(_ app: String) -> [[UInt8]] {
    let key = Array(key(app).utf8)
    guard !key.isEmpty else { return [] }
    return [key] + key.indices.dropFirst().filter { key[$0] == UInt8(ascii: ".") }.map { Array(key[..<$0]) }
  }

  static func isBelow(_ app: String, _ parent: String) -> Bool {
    keyAndThoseAbove(app).dropFirst().contains(Array(key(parent).utf8))
  }
}
