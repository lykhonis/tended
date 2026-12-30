extension KeyedDecodingContainer {
  /// Milliseconds since 1970 in UTC, refused when no observation could have that time.
  func decodeTime(forKey key: Key) throws -> Int64 {
    let time = try decode(Int64.self, forKey: key)
    guard ObservationLimits.time.contains(time) else {
      throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "Time out of range")
    }
    return time
  }
}
