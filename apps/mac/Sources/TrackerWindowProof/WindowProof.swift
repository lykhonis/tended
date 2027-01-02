import Foundation
import TrackerCollect
import TrackerCore

@main
enum WindowProof {
  static func main() async throws {
    if LibraryProbe.isAsked(Array(CommandLine.arguments.dropFirst())) {
      print(LibraryProbe.word(forLibrary: LibraryProbe.library))
      return
    }
    let exitCode = await StopSignals.cancelling { await run() }
    // `open -W` fails when the process ends before `open` has found it.
    try await Task.sleep(for: .seconds(2))
    exit(exitCode)
  }

  private static func run() async -> Int32 {
    guard let arguments = ProofArguments(Array(CommandLine.arguments.dropFirst())) else {
      tell("Usage: \(ProofArguments.usage)")
      return EX_USAGE
    }
    let guardian = ReadingGuard(processes: .system)
    let system = ProofSystem(
      isTrusted: AccessibilityTrust.isTrusted, signature: CodeSignature.ofRunningCode, probe: LibraryProbe.ownStart,
      systemIntegrity: integrityStatus, now: { Date.now.milliseconds }, pause: { try await Task.sleep(for: $0) },
      processorSeconds: processorSeconds,
      processes: .system, guardian: guardian,
      windows: SystemWindows(mayRead: guardian.mayRead),
      apps: SystemApps(), tabReader: { tabReader(for: $0, mayRead: guardian.mayRead, onLate: $1) },
      chrome: ChromeDriver(mayRead: guardian.mayRead), pages: PageServer(), invented: "/private/tmp/tended-proof")
    do {
      try await ProofRun(arguments: arguments, system: system).run()
      return EXIT_SUCCESS
    } catch {
      tell("The results could not be written (\(error.domainAndCode))")
      return EXIT_FAILURE
    }
  }

  private static func tabReader(
    for route: TabRoute, mayRead: @escaping @Sendable (Int32) -> Bool, onLate: @escaping @Sendable () -> Void
  ) -> any TabReading {
    switch route {
    case .accessibility: ChromeAccessibilityTabReader(mayRead: mayRead, onLate: onLate)
    case .appleEvents: ChromeTabReader(mayRead: mayRead, onLate: onLate)
    }
  }

  private static func processorSeconds() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return [usage.ru_utime, usage.ru_stime].reduce(0) { $0 + Double($1.tv_sec) + Double($1.tv_usec) / 1_000_000 }
  }

  private static func integrityStatus() -> String {
    switch Command.output(of: "/usr/bin/csrutil", ["status"], environment: [:]) {
    case .success(let printed): printed
    case .failure(let failure): "The integrity status is not known. \(failure.reason)"
    }
  }

  private static func tell(_ message: String) {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
  }
}
