/// Why the plugin could not record a line.
public enum DropReason: String, Sendable, CaseIterable, Codable {
  case writeFailed, sizeLimit, oversized, unexpectedEvent, callFailed
}
