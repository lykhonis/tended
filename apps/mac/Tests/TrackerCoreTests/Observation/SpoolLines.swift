import Foundation
import TrackerCore
import TrackerTestSupport

enum SpoolLines {
  static func valid() throws -> [Data] {
    try all(in: Fixtures.url("spool/v1/valid.jsonl"))
  }

  static func all(in file: URL) throws -> [Data] {
    try Data(contentsOf: file).split(separator: newline).map { Data($0) }
  }

  static func invalid(_ name: String) throws -> Data {
    let content = try Data(contentsOf: Fixtures.url("spool/v1/invalid/\(name).jsonl"))
    return content.last == newline ? content.dropLast() : content
  }

  static func line(
    v: String = "1", id: String = #""id-1""#, source: String = #""opencode.server""#, kind: String,
    at: String = "1768467600000", sessionID: String? = #""ses_sample""#, data: String = "{}"
  ) -> Data {
    let session = sessionID.map { #","sessionID":\#($0)"# } ?? ""
    return Data(
      #"{"v":\#(v),"id":\#(id),"source":\#(source),"kind":"\#(kind)","at":\#(at)\#(session),"data":\#(data)}"#.utf8)
  }

  static func encode(_ observation: Observation) throws -> Data {
    try JSONEncoder().encode(VersionedLine(observation: observation))
  }

  private static let newline = UInt8(ascii: "\n")
}

private struct VersionedLine: Encodable {
  let observation: Observation

  private enum CodingKeys: CodingKey { case v }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(1, forKey: .v)
    try observation.encode(to: encoder)
  }
}
