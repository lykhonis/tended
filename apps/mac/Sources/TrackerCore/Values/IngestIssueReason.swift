/// Why a spool line was not stored.
public enum IngestIssueReason: String, Sendable, CaseIterable {
  /// A last line without a newline, left by a writer that is gone. Only the reader of the spool gives this reason.
  case damaged
  case notJSON, unsupportedVersion, unknownKind, wrongShape, oversized
}
