import Foundation
import Testing
import TrackerTestSupport

/// The built tool, stopped after it has stored a session and while it waits for the messages of the next one.
@Suite(.serialized, .timeLimit(.minutes(5))) struct InterruptedEvaluationTests {
  /// One evaluation with an invented `opencode` and a title that no other has.
  private final class Run {
    let title = "Confidential launch \(UUID().uuidString)"
    let process: Process
    private let inputs: TemporaryFolder
    private let errorOutput = Pipe()
    private let ended = AsyncStream.makeStream(of: Void.self)

    init() throws {
      let title = title
      inputs = try TemporaryFolder(prefix: "tracker-dev-tool")
      let path = inputs.path
      let sessions = ["ses_a", "ses_b"].map { id in
        #"{"id":"\#(id)","title":"\#(title)","projectID":"prj_a","location":{"directory":"/Users/example/secret"},"#
          + #""time":{"created":1767603600000,"updated":1767603600000}}"#
      }
      try Data(#"{"data":[\#(sessions.joined(separator: ","))],"cursor":{}}"#.utf8)
        .write(to: URL(filePath: "\(path)/sessions.json"))
      try Data("{}".utf8).write(to: URL(filePath: "\(path)/empty.json"))
      // The process of the tests stands for the background service, which must be registered and alive.
      let service = getpid()
      try Data(#"{"url":"http://127.0.0.1:4096","pid":\#(service)}"#.utf8)
        .write(to: URL(filePath: "\(path)/service.json"))
      let script = """
        #!/bin/sh
        case "$*" in
          'debug paths') echo 'state \(path)' ;;
          *'/api/info'*) echo '{"pid":\(service)}' ;;
          *session.list*) cat '\(path)/sessions.json' ;;
          *sessionID=ses_b*) touch '\(path)/waiting'; exec sleep 25 ;;
          *sessionID=ses_a*type=user*)
            echo '{"data":[{"id":"msg_a","type":"user","time":{"created":1767603600000}}],"cursor":{}}' ;;
          *) echo '{"data":[],"cursor":{}}' ;;
        esac
        """
      try Data(script.utf8).write(to: URL(filePath: "\(path)/opencode"))
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: "\(path)/opencode")
      process = BuiltTool.process(
        [
          "evaluate-history", "--from", "2026-01-05", "--to", "2026-01-06", "--mapping", "\(path)/empty.json",
          "--expected", "\(path)/empty.json",
        ], environment: ["PATH": "\(path):/usr/bin:/bin"])
      process.standardError = errorOutput
      // `waitUntilExit` can miss the end of a process that was started on another thread.
      process.terminationHandler = { [ended] _ in ended.continuation.finish() }
    }

    deinit {
      if process.isRunning { kill(process.processIdentifier, SIGKILL) }
      if let folder = folder() {
        chflags(folder.path(percentEncoded: false), 0)
        try? FileManager.default.removeItem(at: folder)
      }
    }

    func startAndWait() async throws -> URL {
      try process.run()
      while !FileManager.default.fileExists(atPath: "\(inputs.path)/waiting") {
        try #require(process.isRunning)
        try await Task.sleep(for: .milliseconds(20))
      }
      return try #require(folder(), "the title is not in a database on disk")
    }

    /// The folder of this run, told by the title in its database.
    func folder() -> URL? {
      let folders = try? FileManager.default.contentsOfDirectory(
        at: FileManager.default.temporaryDirectory.appending(path: "history-evaluation"),
        includingPropertiesForKeys: nil)
      return folders?.first { folder in
        // What was written last can still be in the write-ahead log.
        ["tracker.sqlite", "tracker.sqlite-wal"].contains { name in
          (try? Data(contentsOf: folder.appending(path: name)))?.range(of: Data(title.utf8)) != nil
        }
      }
    }

    /// What it wrote about errors until its end.
    func stop(_ signal: Int32) async -> String {
      kill(process.processIdentifier, signal)
      for await _ in ended.stream {}
      return String(decoding: errorOutput.fileHandleForReading.availableData, as: UTF8.self)
    }
  }

  @Test(arguments: [SIGINT, SIGTERM, SIGHUP])
  func aStoppedEvaluationLeavesNothingAndExitsWithTheStatusOfTheSignal(signal: Int32) async throws {
    let run = try Run()
    let folder = try await run.startAndWait()
    let stopped = ContinuousClock.now
    let errors = await run.stop(signal)
    // It does not wait for the answer of opencode.
    #expect(ContinuousClock.now - stopped < .seconds(15))
    #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
    #expect(run.process.terminationReason == .exit && run.process.terminationStatus == 128 + signal)
    #expect(errors.isEmpty)
  }

  @Test func theFolderOfADeadRunIsRemovedByTheNextAndThatOfAnActiveOneIsNot() async throws {
    let (active, dead, next) = (try Run(), try Run(), try Run())
    let activeFolder = try await active.startAndWait()
    let deadFolder = try await dead.startAndWait()
    _ = await dead.stop(SIGKILL)
    #expect(FileManager.default.fileExists(atPath: deadFolder.path(percentEncoded: false)))

    _ = try await next.startAndWait()
    #expect(!FileManager.default.fileExists(atPath: deadFolder.path(percentEncoded: false)))
    #expect(active.process.isRunning && active.folder() == activeFolder)
    _ = await next.stop(SIGTERM)
    #expect(active.folder() == activeFolder)
    _ = await active.stop(SIGTERM)
  }

  @Test func aFolderThatCannotBeRemovedIsNamedWithoutTheHistory() async throws {
    let run = try Run()
    let folder = try await run.startAndWait()
    chflags(folder.path(percentEncoded: false), UInt32(UF_IMMUTABLE))
    let errors = await run.stop(SIGTERM)
    #expect(run.process.terminationStatus == 128 + SIGTERM)
    #expect(errors.contains(folder.lastPathComponent))
    #expect(!errors.contains(run.title) && !errors.contains("secret"))
  }
}
