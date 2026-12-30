import Foundation
import System

/// Puts a command in the place of this process, so it has the terminal, the signals and the exit status by itself.
enum ReplacedProcess {
  /// Finds the command on the `PATH` of this process. It comes back only to throw, when nothing could be started.
  static func run(_ command: [String], environment: [String: String]) throws -> Int32 {
    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    // The thread this runs on can hold signals back, and the command would get none of them.
    var none = sigset_t()
    sigemptyset(&none)
    posix_spawnattr_setsigmask(&attributes, &none)
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETEXEC | POSIX_SPAWN_SETSIGMASK))
    let error = withPointers(command) { arguments in
      withPointers(environment.map { "\($0.key)=\($0.value)" }) { variables in
        posix_spawnp(nil, command[0], nil, &attributes, arguments, variables)
      }
    }
    posix_spawnattr_destroy(&attributes)
    throw Errno(rawValue: error)
  }

  private static func withPointers<Result>(
    _ texts: [String], _ body: ([UnsafeMutablePointer<CChar>?]) -> Result
  ) -> Result {
    let copies = texts.map { strdup($0) }
    defer { for copy in copies { free(copy) } }
    return body(copies + [nil])
  }
}
