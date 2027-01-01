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
    try content(of: trustFile)
  }

  func remember(_ trust: FirstTrust) throws {
    try PrivateFile.write(JSONEncoder().encode(trust), to: trustFile)
  }

  private var startedFile: String { "\(path)/started-apps.json" }

  func startedApps() throws -> [StartedApp] { try list(in: startedFile) }

  func remember(startedApps: [StartedApp]) throws { try keep(startedApps, in: startedFile) }

  private var heldFile: String { "\(path)/held-folders.json" }

  func heldFolders() throws -> [String] { try list(in: heldFile) }

  func remember(heldFolders: [String]) throws { try keep(heldFolders, in: heldFile) }

  private func list<Item: Decodable>(in file: String) throws -> [Item] {
    try content(of: file) ?? []
  }

  private func content<Content: Decodable>(of file: String) throws -> Content? {
    guard FileManager.default.fileExists(atPath: file) else { return nil }
    let url = URL(filePath: file)
    do {
      return try JSONDecoder().decode(Content.self, from: Data(contentsOf: url))
    } catch {
      throw DamagedFile(name: url.lastPathComponent)
    }
  }

  private func keep<Item: Encodable>(_ items: [Item], in file: String) throws {
    if !items.isEmpty {
      try PrivateFile.write(JSONEncoder().encode(items), to: file)
    } else if FileManager.default.fileExists(atPath: file) {
      try FileManager.default.removeItem(atPath: file)
    }
  }

  func record(_ readings: [GuardedReading], row: ProofRow, name: String) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let lines = try readings.map { try encoder.encode($0.timed) + Data("\n".utf8) }
    try PrivateFile.write(Data(lines.joined()), to: "\(path)/recordings/\(row.rawValue)-\(name).jsonl")
  }
}
