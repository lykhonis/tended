/// A place in the configuration file. Line and column begin at 1.
public struct SourceMark: Sendable, Equatable, Codable {
  public let line: Int
  public let column: Int

  public init(line: Int, column: Int) {
    self.line = line
    self.column = column
  }
}

/// The configuration file as plain values, before any rule is applied. Whoever makes it from a text refuses aliases,
/// tags and repeated keys, which it cannot show.
public indirect enum ConfigTree: Sendable, Equatable, Codable {
  /// The entries in the order of the file.
  case map([ConfigTreeEntry], SourceMark?)
  case list([ConfigTree], SourceMark?)
  /// The characters as written, never converted.
  case scalar(String, quoted: Bool, SourceMark?)

  var mark: SourceMark? {
    switch self {
    case .map(_, let mark), .list(_, let mark), .scalar(_, _, let mark): mark
    }
  }
}

public struct ConfigTreeEntry: Sendable, Equatable, Codable {
  public let key: String
  public let keyMark: SourceMark?
  public let value: ConfigTree

  public init(key: String, keyMark: SourceMark?, value: ConfigTree) {
    self.key = key
    self.keyMark = keyMark
    self.value = value
  }
}
