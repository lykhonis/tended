import Foundation
import TrackerCore

struct FirstTrust: Codable {
  let build: String
  let identifier: String
  let certificateHash: String
  let isHardened: Bool?
}

struct ProofFolder {
  let path: String

  private var trustFile: String { "\(path)/trust.json" }

  func firstTrust() throws -> FirstTrust? {
    guard FileManager.default.fileExists(atPath: trustFile) else { return nil }
    return try JSONDecoder().decode(FirstTrust.self, from: Data(contentsOf: URL(filePath: trustFile)))
  }

  func remember(_ trust: FirstTrust) throws {
    try PrivateFile.write(JSONEncoder().encode(trust), to: trustFile)
  }

  func record(_ readings: [GuardedReading], row: ProofRow, app: String) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let lines = try readings.map { try encoder.encode($0.timed) + Data("\n".utf8) }
    try PrivateFile.write(Data(lines.joined()), to: "\(path)/recordings/\(row.rawValue)-\(app).jsonl")
  }
}
