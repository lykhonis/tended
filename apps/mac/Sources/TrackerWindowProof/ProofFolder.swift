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

  private var startedFile: String { "\(path)/started-apps.json" }

  func startedApps() throws -> [StartedApp] {
    guard FileManager.default.fileExists(atPath: startedFile) else { return [] }
    return try JSONDecoder().decode([StartedApp].self, from: Data(contentsOf: URL(filePath: startedFile)))
  }

  func remember(startedApps: [StartedApp]) throws {
    if !startedApps.isEmpty {
      try PrivateFile.write(JSONEncoder().encode(startedApps), to: startedFile)
    } else if FileManager.default.fileExists(atPath: startedFile) {
      try FileManager.default.removeItem(atPath: startedFile)
    }
  }

  func record(_ readings: [GuardedReading], row: ProofRow, name: String) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let lines = try readings.map { try encoder.encode($0.timed) + Data("\n".utf8) }
    try PrivateFile.write(Data(lines.joined()), to: "\(path)/recordings/\(row.rawValue)-\(name).jsonl")
  }
}
