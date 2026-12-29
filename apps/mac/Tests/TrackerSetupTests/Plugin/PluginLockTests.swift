import Foundation
import Testing
import TrackerCore
import TrackerSetup

/// Two copies of the app share the folders of the app.
@Suite(.timeLimit(.minutes(2))) struct PluginLockTests {
  private let bench: SetupBench

  init() throws {
    bench = try SetupBench()
  }

  @Test func twoInstallersAtOnceLeaveAWholePlugin() async throws {
    let whole = try await bench.installedWhole()
    for round in 1...40 {
      let (first, second) = (bench.installer(wait: Self.wait), bench.installer(wait: Self.wait))
      let plan = try await first.plan()
      async let one: Void = first.install(plan)
      async let other: Void = second.install(plan)
      _ = try await (one, other)
      try #require(try bench.configuration().only(bench.installedName) == whole, "round \(round)")
    }
  }

  @Test func twoProcessesAtOnceLeaveAWholePlugin() async throws {
    let whole = try await bench.installedWhole()
    async let one: Void = Self.installManyTimes(bench.root)
    async let other: Void = Self.installManyTimes(bench.root)
    _ = await (one, other)
    #expect(try bench.configuration().only(bench.installedName) == whole)
    #expect(try bench.names(in: bench.paths.staging).isEmpty)
  }

  private static func installManyTimes(_ root: String) async {
    await #expect(processExitsWith: .success) { [root] in
      let bench = SetupBench(of: root)
      let installer = bench.installer(wait: Self.wait)
      let plan = try await installer.plan()
      for _ in 1...20 { try await installer.install(plan) }
    }
  }

  @Test func aLockEndsWithItsProcess() async throws {
    try await bench.install()
    let file = bench.lockFile
    await #expect(processExitsWith: .signal(SIGKILL)) { [file = file as String] in
      _ = try #require(try SystemSetupFiles().lock(file))
      kill(getpid(), SIGKILL)
      // Without this the process could end by itself before the signal arrives.
      try await Task.sleep(for: .seconds(10))
    }
    let lock = try #require(try SystemSetupFiles().lock(file))
    lock.release()
  }

  @Test func anOperationWaitsUntilTheLockIsReleased() async throws {
    try await bench.install()
    let lock = try #require(try SystemSetupFiles().lock(bench.lockFile))
    let waits = Counter()
    let installer = bench.installer(wait: { _ in if waits.next() == 3 { lock.release() } })
    try await installer.remove()
    #expect(waits.count == 3)
    #expect(!bench.exists(bench.installed))
  }

  @Test func waitingForTheLockHasAnEndAndChangesNothing() async throws {
    try await bench.install()
    let plan = try await bench.installer().plan()
    let lock = try #require(try SystemSetupFiles().lock(bench.lockFile))
    defer { lock.release() }
    let before = try bench.everything()
    await #expect(throws: InstallError.busy) { try await bench.installer().install(plan) }
    #expect(bench.waits == Array(repeating: .milliseconds(100), count: 50))
    await #expect(throws: InstallError.busy) { try await bench.installer().remove() }
    await #expect(throws: InstallError.busy) { try await bench.installer().check() }
    #expect(try bench.everything() == before)
  }

  // MARK: A check while another copy changes the plugin

  @Test func aCheckDuringAReinstallSeesNoMissingPlugin() async throws {
    try await bench.install()
    bench.opencode.answer([try bench.answer("active")])
    let reached = AsyncStream.makeStream(of: Void.self)
    let checked = DispatchSemaphore(value: 0)
    // The other copy stops where the old plugin is gone and the new one is not there yet.
    let files = ChangingFiles(onChange: { [bench] change, moment in
      guard change.name.hasSuffix(" to \(bench.installed)"), moment == .before else { return }
      reached.continuation.finish()
      checked.wait()
    })
    let other = bench.installer(files: files)
    async let install: Void = other.install(other.plan())
    for await _ in reached.stream {}
    let waits = Counter()
    let health = try await bench.installer(wait: { duration in
      if waits.next() == 1 { checked.signal() }
      try await Self.wait(duration)
    }).check()
    #expect(health == .installed)
    #expect(waits.count > 0)
    if waits.count == 0 { checked.signal() }
    try await install
  }

  @Test func aCheckDuringARemoveDoesNotReportWhatIsGone() async throws {
    try await bench.install()
    let bench = bench
    let without = try bench.answer("without")
    let opencode = ActingOpencode(bench.opencode) { try await bench.installer().remove() }
    bench.opencode.answer([without])
    #expect(try await bench.installer(opencode: opencode).check() == .notInstalled)
  }

  private static let wait: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
}

/// Does something before its first answer.
private final class ActingOpencode: OpencodeRunning {
  private let opencode: FakeOpencode
  private let act: @Sendable () async throws -> Void
  private let calls = Counter()

  init(_ opencode: FakeOpencode, act: @escaping @Sendable () async throws -> Void) {
    self.opencode = opencode
    self.act = act
  }

  func run(_ arguments: [String]) async throws -> CommandOutput {
    if calls.next() == 1 { try await act() }
    return try await opencode.run(arguments)
  }

  func version() async throws -> String { try await opencode.version() }
  func configDirectory() async throws -> String { try await opencode.configDirectory() }
}
