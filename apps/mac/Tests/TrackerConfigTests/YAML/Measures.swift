import Foundation

/// The time this thread worked since it was made. Other tests that run at the same time do not count.
struct ThreadClock {
  private let start = Self.now()

  var seconds: Double { Double(Self.now() - start) / 1e9 }

  private static func now() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
  }
}

/// How far the largest memory use of this process has risen since it was made.
struct MemoryUse {
  private let start = try? Self.largest()

  func growth() throws -> UInt64 {
    guard let start else { throw POSIXError(.EIO) }
    return try Self.largest() - start
  }

  private static func largest() throws -> UInt64 {
    var usage = rusage_info_v4()
    let code = withUnsafeMutablePointer(to: &usage) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
    }
    guard code == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    return usage.ri_lifetime_max_phys_footprint
  }
}
