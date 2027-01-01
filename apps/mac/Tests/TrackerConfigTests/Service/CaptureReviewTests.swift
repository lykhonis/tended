import Foundation
import Testing
import TrackerCore

@testable import TrackerConfig

@Suite(.timeLimit(.minutes(1))) struct CaptureReviewTests {
  private static let excluding = CaptureSettings(
    windows: false, chromeTabs: false, excludedApps: [], excludedSites: ["bank.example"])
  private static let lastText = handText(rate: "106")
  private static let bankGoes = CaptureWidening(
    version: 5, acceptedAt: 0,
    change: ConfigChange(path: "/capture/excludedSites/bank.example", before: "bank.example", after: nil))
  private static let windowsGoOn = ConfigChange(path: "/capture/windows", before: "false", after: "true")

  private func benchWhoseFifthVersionWidens() throws -> ServiceBench {
    let versions = (1...6).map { number in
      let document = sample(rate: Decimal(100 + min(number, 4) + (number == 6 ? 2 : 0)))
      return (
        document.replacing(capture: number < 5 ? Self.excluding : .defaults), handText(rate: "\(100 + number)")
      )
    }
    return try ServiceBench(versions, file: Self.lastText, kept: Self.lastText)
  }

  private func store(_ capture: CaptureSettings, rate: Int, in bench: ServiceBench) throws -> Int {
    let text = handText(rate: "\(rate)")
    let version = try bench.store.connection(Power()).appendConfigVersion(
      source: text, document: sample(rate: Decimal(rate)).replacing(capture: capture), origin: .file, acceptedAt: 7,
      acceptedDay: today, applyFrom: nil, fileSHA256: sha(text))
    bench.disk.save(text)
    return version
  }

  @Test func aChangeThatWidenedIsListedAfterALaterVersionAndEachStart() async throws {
    let bench = try benchWhoseFifthVersionWidens()
    for _ in 0..<2 {
      let service = bench.service()
      try await service.start()
      #expect(await service.overview.captureWidenings == [Self.bankGoes])
      #expect(await service.overview.notice == nil)
    }
  }

  @Test func theFirstVersionFromTheFileIsListedAtEachStart() async throws {
    let text = handText(rate: "100")
    let recording = sample(rate: 100).replacing(capture: .defaults.replacing(windows: true))
    let bench = try ServiceBench([(recording, text)], file: text, kept: text)
    for _ in 0..<2 {
      let service = bench.service()
      try await service.start()
      #expect(
        await service.overview.captureWidenings == [
          CaptureWidening(version: 1, acceptedAt: 0, change: Self.windowsGoOn)
        ])
    }
  }

  @Test func aReviewEmptiesTheListForThisServiceAndTheNext() async throws {
    let bench = try benchWhoseFifthVersionWidens()
    let service = bench.service()
    try await service.start()
    let before = await service.overview
    for _ in 0..<2 {
      try await service.reviewCapture(through: 5)
      let after = await service.overview
      #expect(after.captureWidenings.isEmpty)
      #expect(after.versionInForce == before.versionInForce && after.state == before.state)
    }
    let next = bench.service()
    try await next.start()
    #expect(await next.overview.captureWidenings.isEmpty)
  }

  @Test func aListenerIsToldOfTheReview() async throws {
    let service = try benchWhoseFifthVersionWidens().service()
    try await service.start()
    var updates = await service.updates.makeAsyncIterator()
    let next = try #require(await updates.next())
    #expect(next.captureWidenings == [Self.bankGoes])
    try await service.reviewCapture(through: 5)
    #expect(await updates.next()?.captureWidenings == [])
  }

  @Test func whatWidensAfterTheReviewIsListedAfterTheNextLook() async throws {
    let bench = try benchWhoseFifthVersionWidens()
    let service = bench.service()
    try await service.start()
    try await service.reviewCapture(through: 6)
    let version = try store(.defaults.replacing(windows: true), rate: 120, in: bench)
    try await service.look()
    #expect(
      await service.overview.captureWidenings == [
        CaptureWidening(version: version, acceptedAt: 7, change: Self.windowsGoOn)
      ])
  }

  @Test func aReviewLeavesWhatWidenedInALaterVersion() async throws {
    let bench = try benchWhoseFifthVersionWidens()
    let version = try store(.defaults.replacing(windows: true), rate: 120, in: bench)
    let service = bench.service()
    try await service.start()
    #expect(await service.overview.captureWidenings.map(\.version) == [5, version])
    try await service.reviewCapture(through: 5)
    #expect(await service.overview.captureWidenings.map(\.version) == [version])
  }

  @Test func aReviewThatIsNotStoredThrowsAndChangesNothing() async throws {
    let bench = try benchWhoseFifthVersionWidens()
    let service = bench.service()
    try await service.start()
    let before = await service.overview
    bench.store.fail([.appendAction])
    await #expect(throws: StoreFailure.self) { try await service.reviewCapture(through: 5) }
    #expect(await service.overview == before)
    bench.store.fail([])
    try await service.look()
    #expect(await service.overview.captureWidenings == [Self.bankGoes])
  }

  @Test func aReviewLeavesInForceWhatIsInForceWhileNothingCanBeRead() async throws {
    let bench = try benchWhoseFifthVersionWidens()
    let service = bench.service()
    try await service.start()
    bench.store.fail([.readAfterRow])
    try await service.reviewCapture(through: 5)
    #expect(await service.overview.captureWidenings.isEmpty)
    #expect(await service.overview.versionInForce == 6)
  }

  @Test func aLookThatFailsLeavesTheList() async throws {
    let bench = try benchWhoseFifthVersionWidens()
    let service = bench.service()
    try await service.start()
    bench.store.fail([.read])
    await #expect(throws: StoreFailure.self) { try await service.look() }
    #expect(await service.overview.lookProblem == .storeFailed)
    #expect(await service.overview.captureWidenings == [Self.bankGoes])
  }

  @Test func aRowStoredBeforeTheReadingFailsLeavesTheListAndNotTheNotice() async throws {
    let bench = try benchWhoseFifthVersionWidens()
    let service = bench.service()
    try await service.start()
    _ = try await service.submit(sample(rate: 120), appliesFrom: nil, versionInForce: 6)
    #expect(await service.overview.notice != nil)
    bench.store.fail([.readAfterRow])
    _ = try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 7)
    #expect(await service.overview.versionInForce == nil)
    #expect(await service.overview.notice == nil)
    #expect(await service.overview.captureWidenings == [Self.bankGoes])
  }
}
