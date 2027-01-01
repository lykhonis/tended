extension WebAddress {
  static func hostAndThoseAbove(_ host: String) -> [[UInt8]] {
    let host = Array(comparableHost(host).utf8)
    guard !host.isEmpty else { return [] }
    return [host] + host.indices.filter { host[$0] == UInt8(ascii: ".") }.map { Array(host[($0 + 1)...]) }
  }
}
