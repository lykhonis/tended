import Foundation

struct ExecutableSearch {
  let environment: [String: String]
  let loginShell: String
  let timeLimit: Duration

  func find(_ name: String) async -> String? {
    if let own = find(name, on: environment["PATH"]) { return own }
    return find(name, on: await loginShellPath())
  }

  private func find(_ name: String, on path: String?) -> String? {
    (path ?? "").split(separator: ":")
      .filter { $0.hasPrefix("/") }
      .map { "\($0)/\(name)" }
      .first(where: isExecutable)
  }

  private func isExecutable(_ path: String) -> Bool {
    var isFolder: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && !isFolder.boolValue
      && FileManager.default.isExecutableFile(atPath: path)
  }

  /// `nil` when the shell cannot tell. An app started from the Dock does not have the `PATH` of the owner's terminal.
  private func loginShellPath() async -> String? {
    // `printenv` gives the same form for every shell. The shell's profile may print lines of its own before it.
    let output = try? await ChildProcess.run(
      loginShell, ["-l", "-c", "/usr/bin/printenv PATH"], environment: environment, timeLimit: timeLimit)
    guard let output, output.exitCode == 0 else { return nil }
    return String(decoding: output.stdout, as: UTF8.self).split(separator: "\n").last.map(String.init)
  }
}
