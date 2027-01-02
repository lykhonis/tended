public enum ConfigIssueCode: String, Sendable, Equatable, Codable {
  case syntax, tooLarge, tooDeep, notOneDocument, aliasNotAllowed, tagNotAllowed
  case unknownKey, duplicateKey, missingKey, wrongType, outOfRange
  case invalidID, duplicateID, duplicateName, invalidPath, duplicatePath
  case invalidAmount, invalidCurrency, currencyMissing, unknownProject, unsupportedVersion, removedID
  case invalidHost, invalidSitePath, duplicateSite, invalidBundle, duplicateApp
}

/// Why a configuration cannot be accepted.
public struct ConfigIssue: Sendable, Equatable, Codable {
  public let code: ConfigIssueCode
  /// Such as `/clients/client-a/rate`. A long part is cut, and characters that cannot be seen are shown as their
  /// codes.
  public let path: String
  /// nil when the value comes from no file.
  public let mark: SourceMark?
  /// For the owner or an agent, in one or two sentences.
  public let detail: String

  public init(code: ConfigIssueCode, path: String, mark: SourceMark?, detail: String) {
    self.code = code
    self.path = path
    self.mark = mark
    self.detail = detail
  }
}

public enum ConfigReadResult: Sendable, Equatable, Codable {
  case document(ConfigDocument)
  /// At least one, in the order of the file, and at most 100. When there are more, the last one says so.
  case issues([ConfigIssue])
}
