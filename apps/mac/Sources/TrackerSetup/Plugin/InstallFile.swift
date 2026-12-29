/// Tells the installed plugin where to write, and which version it is.
struct InstallFile: Codable {
  static let name = "install.json"

  let spoolDirectory: String
  let version: String
}
