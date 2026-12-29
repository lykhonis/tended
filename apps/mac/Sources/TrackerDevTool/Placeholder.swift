import Foundation

@main
enum DevTool {
  static let commands = ["evaluate-history", "sample-data"]

  static func main() {
    FileHandle.standardError.write(Data("Commands to come: \(commands.joined(separator: ", "))\n".utf8))
    exit(64)
  }
}
