import Foundation

enum FolderName {
  static func last(of path: String) -> String { URL(filePath: path).lastPathComponent }
}
