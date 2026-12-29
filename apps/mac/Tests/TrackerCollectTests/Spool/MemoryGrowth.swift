import Foundation
import Synchronization

/// How far the memory of this process rose above its value at the first sample.
final class MemoryGrowth: Sendable {
  private struct Samples {
    var first: UInt64?
    var largest: UInt64 = 0
  }

  private let samples = Mutex(Samples())

  var bytes: UInt64 { samples.withLock { $0.largest - ($0.first ?? 0) } }

  func sample() throws {
    let footprint = try Self.footprint()
    samples.withLock {
      $0.first = $0.first ?? footprint
      $0.largest = max($0.largest, footprint)
    }
  }

  private static func footprint() throws -> UInt64 {
    var usage = rusage_info_v4()
    let code = withUnsafeMutablePointer(to: &usage) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
    }
    guard code == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    return usage.ri_phys_footprint
  }
}
