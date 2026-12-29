import Foundation
import TrackerCore

enum Samples {
  static let living: Int32 = 101
  static let gone: Int32 = 102
  static let firstInstance = "0a1b2c3d4e5f"
  static let secondInstance = "5f4e3d2c1b0a"

  static func name(
    _ part: String = "server", process: Int32 = living, instance: String = firstInstance, startedAt: Int64 = 1000
  ) -> String {
    "\(part)-\(process)-\(instance).\(startedAt).jsonl"
  }

  static func run(_ id: String, at: Int64 = 1000) -> Observation {
    Observation(id: id, source: .server, at: at, sessionID: "ses_sample", data: .runStarted)
  }

  static func line(_ id: String, at: Int64 = 1000, title: String? = nil) -> Data {
    guard let title else { return line(id, kind: "run.started", at: at, data: "{}") }
    return line(id, kind: "session.seen", at: at, data: #"{"title":"\#(title)"}"#)
  }

  static func line(_ id: String, kind: String, at: Int64 = 1000, data: String) -> Data {
    let json =
      #"{"v":1,"id":"\#(id)","source":"opencode.server","kind":"\#(kind)","at":\#(at),"sessionID":"ses_sample","data":\#(data)}"#
    return Data((json + "\n").utf8)
  }

  static let closed =
    Data(
      #"{"v":1,"id":"closed-\#(firstInstance)","source":"opencode.server","kind":"spool.closed","at":9000,"data":{}}"#
        .utf8) + newline

  static let newline = Data("\n".utf8)
  static let half = Data(#"{"v":1,"id":"half","#.utf8)

  static func filler(_ count: Int) -> Data {
    Data(repeating: UInt8(ascii: "x"), count: count)
  }
}
