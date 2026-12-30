import Foundation

/// How the files in a folder of ours are written and read.
extension SetupFiles {
  /// The file outlasts a loss of power when this returns.
  func createLasting(_ path: String, _ content: Data) throws {
    try createFile(path, content)
    try writeThrough(path)
  }

  func createLastingJSON(_ path: String, _ value: some Encodable) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try createLasting(path, encoder.encode(value))
  }

  /// `nil` when the file cannot be read or holds something else.
  func readJSON<Value: Decodable>(_ type: Value.Type, _ path: String) -> Value? {
    try? JSONDecoder().decode(type, from: read(path))
  }

  /// Whether each file is in the folder with exactly this content. The names are relative to the folder, and whatever
  /// else it holds does not count: Finder, for one, leaves files of its own.
  func holds(_ content: [String: Data], in folder: String) -> Bool {
    content.allSatisfy { name, data in (try? read("\(folder)/\(name)")) == data }
  }
}
