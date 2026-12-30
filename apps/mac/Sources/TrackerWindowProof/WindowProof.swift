import Foundation
import TrackerCollect

@main
enum WindowProof {
  static func main() async throws {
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
      isTrusted: AccessibilityTrust.isTrusted, pauseOneSecond: { try await Task.sleep(for: .seconds(1)) })
    do {
      try await ProofRun(arguments: arguments, system: system).run()
      return EXIT_SUCCESS
    } catch {
      tell("The results could not be written: \(error)")
      return EXIT_FAILURE
    }
  }

  private static func tell(_ message: String) {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
  }
}
