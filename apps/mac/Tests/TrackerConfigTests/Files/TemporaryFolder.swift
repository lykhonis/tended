import Foundation

/// A folder of its own below the temporary folder, removed with this value.
final class TemporaryFolder: Sendable {
  let path: String

  init() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "tracker-config-\(UUID().uuidString)")
    path = url.path(percentEncoded: false)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
  }

  deinit {
    try? FileManager.default.removeItem(atPath: path)
  }

  func write(_ text: String, to name: String) throws {
    try Data(text.utf8).write(to: URL(filePath: "\(path)/\(name)"))
  }

  func text(_ name: String) throws -> String {
    try String(contentsOf: URL(filePath: "\(path)/\(name)"), encoding: .utf8)
  }

  /// The type and the permissions, of a symbolic link those of the link.
  func mode(_ name: String) throws -> mode_t {
    var status = stat()
    guard lstat("\(path)/\(name)", &status) == 0 else { throw CocoaError(.fileNoSuchFile) }
    return status.st_mode
  }

  /// As the owner or a tool would, such as `everyone allow read`.
  func addAccess(_ entry: String, to name: String) throws {
    let tool = Process()
    tool.executableURL = URL(filePath: "/bin/chmod")
    tool.arguments = ["+a", entry, "\(path)/\(name)"]
    try tool.run()
    tool.waitUntilExit()
    guard tool.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
  }

  func hasAccessList(_ name: String) -> Bool {
    guard let list = acl_get_link_np("\(path)/\(name)", ACL_TYPE_EXTENDED) else { return false }
    acl_free(UnsafeMutableRawPointer(list))
    return true
  }

  func entries(_ name: String = "") throws -> Set<String> {
    Set(try FileManager.default.contentsOfDirectory(atPath: "\(path)/\(name)"))
  }
}
