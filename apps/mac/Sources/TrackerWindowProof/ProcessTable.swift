import Darwin
import Dispatch

struct ProcessTable: Sendable {
  let startTime: @Sendable (_ processID: Int32) -> Int64?
  let whenEnded: @Sendable (_ processID: Int32, _ handler: @escaping @Sendable () -> Void) -> Void
}

enum Entrance: Equatable {
  case entered(startedAt: Int64)
  case ranBefore, ended
}

extension ProcessTable {
  func entrance(of processID: Int32, askedAt: Int64) -> Entrance {
    guard let startTime = startTime(processID) else { return .ended }
    return startTime >= askedAt ? .entered(startedAt: startTime) : .ranBefore
  }
}

extension ProcessTable {
  static let system = ProcessTable(startTime: systemStartTime, whenEnded: tellSystemEnd)

  private static func systemStartTime(of processID: Int32) -> Int64? {
    var information = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(processID, PROC_PIDTBSDINFO, 0, &information, size) == size else { return nil }
    return Int64(information.pbi_start_tvsec) * 1000 + Int64(information.pbi_start_tvusec) / 1000
  }

  private static func tellSystemEnd(of processID: Int32, to handler: @escaping @Sendable () -> Void) {
    let source = DispatchSource.makeProcessSource(identifier: processID, eventMask: .exit, queue: .global())
    source.setEventHandler {
      handler()
      source.cancel()
    }
    source.activate()
  }
}
