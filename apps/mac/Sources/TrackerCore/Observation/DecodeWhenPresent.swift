extension KeyedDecodingContainer {
  /// Unlike `decodeIfPresent`, refuses `null`: a field without a value is left out.
  func decodeWhenPresent<Value: Decodable>(_ type: Value.Type, forKey key: Key) throws -> Value? {
    contains(key) ? try decode(type, forKey: key) : nil
  }
}
