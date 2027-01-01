import Foundation

enum FolderPath {
  /// Equal for two paths that are one folder on the Mac's default volume, which makes no difference between upper and
  /// lower case.
  static func key(_ path: String) -> String {
    path.folding(options: .caseInsensitive, locale: nil)
  }

  /// Split by Unicode scalar, because a slash and a combining mark after it are one `Character`.
  static func names(in path: String) -> [String] {
    path.unicodeScalars.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
  }

  static func comparedNames(of path: String) -> [String] { names(in: path).map(key) }
}
