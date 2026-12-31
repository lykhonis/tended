import Foundation
import TrackerCollect

@main
enum WindowProof {
  static func main() async throws {
    if LibraryProbe.isAsked(Array(CommandLine.arguments.dropFirst())) {
      print(LibraryProbe.word(forLibrary: LibraryProbe.library))
      return
    }
    let exitCode = await run()
    // `open -W` fails when the process ends before `open` has found it.
    try await Task.sleep(for: .seconds(2))
    exit(exitCode)
  }

  private static func run() async -> Int32 {
    guard let arguments = ProofArguments(Array(CommandLine.arguments.dropFirst())) else {
      tell("Usage: \(ProofArguments.usage)")
      return EX_USAGE
    }
    let system = ProofSystem(
      isTrusted: AccessibilityTrust.isTrusted, pauseOneSecond: { try await Task.sleep(for: .seconds(1)) },
      signature: CodeSignature.ofRunningCode, probe: LibraryProbe.ownStart, systemIntegrity: integrityStatus)
    do {
      try await ProofRun(arguments: arguments, system: system).run()
      return EXIT_SUCCESS
    } catch {
      tell("The results could not be written (\(error.domainAndCode))")
      return EXIT_FAILURE
    }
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
