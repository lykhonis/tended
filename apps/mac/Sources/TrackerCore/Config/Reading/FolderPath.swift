import Foundation

enum FolderPath {
  /// Equal for two paths that are one folder on the Mac's default volume, which makes no difference between upper and
  /// lower case.
  static func key(_ path: String) -> String {
    path.folding(options: .caseInsensitive, locale: nil)
  }
}
