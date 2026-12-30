public enum ConfigActionKind: String, Sendable, Equatable, Codable {
  case applyFrom, undo
}

public enum ConfigUndoOutcome: Sendable, Equatable {
  case stored
  case blocked([String])
}

/// Keeps every accepted configuration and the owner's actions on it.
public protocol ConfigStoring: Sendable {
  /// Stores, in one transaction, the version, its `apply_from` action when `applyFrom` is given, and `fileSHA256` as
  /// the kept hash when it is given. The hash is given for a version of origin `file`, whose text the file holds, and
  /// nil for one of origin `app`, whose text is still to be written. Returns the version number.
  func appendConfigVersion(
    source: String, document: ConfigDocument, origin: ConfigOrigin, acceptedAt: Int64, acceptedDay: LocalDay,
    applyFrom: LocalDay?, fileSHA256: String?
  ) throws -> Int

  /// A later "Apply from…", with its day, or an undo.
  func appendConfigAction(version: Int, kind: ConfigActionKind, day: LocalDay?, at: Int64) throws

  func appendConfigUndo(
    versions: [Int], at: Int64, unlessBlocked blockers: @Sendable (ConfigReferences) -> [String]
  ) throws -> ConfigUndoOutcome

  func configHistory() throws -> ConfigHistory

  /// The exact text of the version.
  func configSource(version: Int) throws -> String

  /// The kept hash: the SHA-256 of the file's text when file and store last agreed; nil before the first time.
  func configFileHash() throws -> String?

  /// Replaces the kept hash. Called only with another value than the stored one.
  func setConfigFileHash(_ sha256: String) throws

  /// The identifiers named by corrections, reverted or not, pins and saved reports.
  func configReferences() throws -> ConfigReferences
}
