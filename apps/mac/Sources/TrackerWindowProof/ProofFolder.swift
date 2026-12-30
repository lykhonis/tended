import Foundation
import TrackerCore

struct FirstTrust: Codable {
  let build: String
  let identifier: String
  let certificateHash: String
}

struct ProofFolder {
  private let folder: URL

  init(path: String) {
    folder = URL(filePath: path, directoryHint: .isDirectory)
  }

  private var trustFile: URL { folder.appending(path: "trust.json") }

  func firstTrust() throws -> FirstTrust? {
    guard FileManager.default.fileExists(atPath: trustFile.path(percentEncoded: false)) else { return nil }
    return try JSONDecoder().decode(FirstTrust.self, from: Data(contentsOf: trustFile))
  }

  func remember(_ trust: FirstTrust) throws {
    try Self.write(JSONEncoder().encode(trust), to: trustFile)
  }

  func record(_ readings: [GuardedReading], row: ProofRow, app: String) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let lines = try readings.map { try encoder.encode($0.timed) + Data("\n".utf8) }
    try Self.write(Data(lines.joined()), to: folder.appending(path: "recordings/\(row.rawValue)-\(app).jsonl"))
  }

  static func write(_ data: Data, to file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file, options: .atomic)
  }
}
