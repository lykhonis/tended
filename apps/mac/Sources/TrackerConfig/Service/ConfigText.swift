import CryptoKit
import Foundation
import TrackerCore

/// A text of the configuration file. Two texts are the same when their hashes are.
struct ConfigText: Sendable {
  let data: Data
  /// Of the bytes, in lower-case hexadecimal digits, as `shasum -a 256` prints it.
  let sha256: String

  init(_ data: Data) {
    self.data = data
    sha256 = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  /// What the app writes for the document.
  init(of document: ConfigDocument) {
    self.init(Data(YAMLConfigCodec.write(Config.write(document), firstLine: Self.firstLine).utf8))
  }

  /// The text in force when no version is.
  static let starter = ConfigText(of: Config.empty)

  private static let firstLine = "# yaml-language-server: $schema=./\(ConfigFile.schema.rawValue)"

  var string: String { String(decoding: data, as: UTF8.self) }

  /// By every rule. `current` is the configuration in force, whose identifiers the text must have.
  func read(current: ConfigDocument) -> ConfigReadResult {
    switch YAMLConfigCodec.read(data) {
    case .tree(let tree): Config.read(tree, current: current)
    case .issues(let issues): .issues(issues)
    }
  }
}
