import Foundation
import TrackerCore

enum WindowDocument {
  static func path(from reported: String) -> String? {
    guard let address = URL(string: reported), address.isFileURL,
      ["", "localhost"].contains(address.host() ?? "")
    else { return nil }
    return address.path
  }

  static func kind(of path: String) -> DocumentKind? {
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) else { return nil }
    return isFolder.boolValue ? .folder : .file
  }
}
