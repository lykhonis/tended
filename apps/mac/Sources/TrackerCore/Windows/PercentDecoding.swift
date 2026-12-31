enum PercentDecoding {
  struct Decoded {
    let value: UInt8
    let start: Int
    let depth: Int
  }

  static let percent = UInt8(ascii: "%")

  static func decode(_ bytes: [UInt8]) -> [Decoded] {
    var decoded: [Decoded] = []
    decoded.reserveCapacity(bytes.count)
    var index = 0
    while index < bytes.count {
      if bytes[index] == percent, let escape = escape(in: bytes, at: index) {
        decoded.append(Decoded(value: escape.value, start: index, depth: escape.depth))
        index += escape.length
      } else {
        decoded.append(Decoded(value: bytes[index], start: index, depth: 0))
        index += 1
      }
    }
    return decoded
  }

  static func firstResidualEscape(in decoded: [Decoded]) -> Int? {
    decoded.indices.first { index in
      decoded[index].value == percent && index + 2 < decoded.count && hexValue(decoded[index + 1].value) != nil
        && hexValue(decoded[index + 2].value) != nil
    }
  }

  private static func escape(in bytes: [UInt8], at start: Int) -> (value: UInt8, length: Int, depth: Int)? {
    var index = start + 1
    var depth = 0
    while let pair = hexPair(in: bytes, at: index) {
      depth += 1
      index += 2
      if pair != percent { return (pair, index - start, depth) }
    }
    return depth > 0 ? (percent, index - start, depth) : nil
  }

  private static func hexPair(in bytes: [UInt8], at index: Int) -> UInt8? {
    guard index + 1 < bytes.count, let high = hexValue(bytes[index]), let low = hexValue(bytes[index + 1]) else {
      return nil
    }
    return high * 16 + low
  }

  private static func hexValue(_ byte: UInt8) -> UInt8? {
    switch byte {
    case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
    case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
    case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
    default: nil
    }
  }
}
