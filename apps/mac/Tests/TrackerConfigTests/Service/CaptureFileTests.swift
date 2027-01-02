import Foundation
import Testing
import TrackerConfig
import TrackerCore
import TrackerTestSupport

@Suite(.timeLimit(.minutes(1))) struct CaptureFileTests {
  private static let recording = CaptureSettings.defaults.replacing(windows: true)

  private func started(_ bench: ServiceBench) async throws -> ConfigService {
    let service = bench.service()
    try await service.start()
    return service
  }

  private func edit(_ text: String, _ bench: ServiceBench, _ service: ConfigService) async throws -> Int64 {
    let count = bench.store.versions.count
    bench.disk.save(text)
    try await service.look()
    let stored = try #require(bench.store.versions.last)
    #expect(bench.store.versions.count == count + 1)
    #expect(stored.origin == .file && stored.source == text)
    return stored.acceptedAt
  }

  private func edit(
    _ capture: CaptureSettings, rate: Int = 100, _ bench: ServiceBench, _ service: ConfigService
  ) async throws -> Int64 {
    try await edit(handText(rate: "\(rate)", capture: capture), bench, service)
  }

  @Test func aFirstFileThatRecordsIsToldUntilItIsReviewed() async throws {
    let bench = try ServiceBench(file: handText(rate: "100", capture: Self.recording))
    var service = try await started(bench)
    let acceptedAt = try #require(bench.store.versions.first?.acceptedAt)
    for _ in 0..<2 {
      #expect(await service.overview.versionInForce == 1)
      #expect(await service.overview.capture == Self.recording)
      #expect(await service.overview.captureWidenings == [windowsGoOn(version: 1, acceptedAt: acceptedAt)])
      service = try await started(bench)
    }
    try await service.reviewCapture(through: 1)
    #expect(await service.overview.captureWidenings.isEmpty)
    service = try await started(bench)
    #expect(await service.overview.captureWidenings.isEmpty)
    #expect(await service.overview.capture == Self.recording)
  }

  @Test func anEditThatSwitchesASourceOnCountsIsToldAndCanBeUndone() async throws {
    let bench = try ServiceBench()
    let service = try await started(bench)
    _ = try await edit(.defaults, bench, service)
    let acceptedAt = try await edit(Self.recording, bench, service)
    #expect(await service.overview.capture == Self.recording)
    #expect(await service.overview.captureWidenings == [windowsGoOn(version: 3, acceptedAt: acceptedAt)])
    #expect(try await service.undo(version: 3, versionInForce: 3) == .undone(.holds(.version)))
    #expect(await service.overview.capture == .defaults)
    #expect(await service.overview.captureWidenings.isEmpty)
  }

  @Test func anExclusionThatWentIsToldAfterALaterEditAndANewStart() async throws {
    let excluding = Self.recording.replacing(excludedSites: ["bank.example"])
    let bench = try ServiceBench()
    var service = try await started(bench)
    for rate in 100...102 { _ = try await edit(excluding, rate: rate, bench, service) }
    try await service.reviewCapture(through: 4)
    let acceptedAt = try await edit(Self.recording, rate: 102, bench, service)
    _ = try await edit(Self.recording, rate: 103, bench, service)
    for _ in 0..<2 {
      #expect(await service.overview.versionInForce == 6)
      #expect(
        await service.overview.captureWidenings
          == [siteIsNoLongerExcluded("bank.example", version: 5, acceptedAt: acceptedAt)])
      service = try await started(bench)
    }
    try await service.reviewCapture(through: 5)
    #expect(await service.overview.captureWidenings.isEmpty)
  }

  @Test func anExclusionReplacedByOneAboveItIsToldOnlyWhenThatOneGoes() async throws {
    let bench = try ServiceBench()
    let service = try await started(bench)
    _ = try await edit(.defaults.replacing(excludedSites: ["mail.bank.example"]), bench, service)
    _ = try await edit(.defaults.replacing(excludedSites: ["bank.example"]), bench, service)
    #expect(await service.overview.capture.excludedSites == ["bank.example"])
    #expect(await service.overview.captureWidenings.isEmpty)
    let acceptedAt = try await edit(.defaults, bench, service)
    #expect(
      await service.overview.captureWidenings
        == [siteIsNoLongerExcluded("bank.example", version: 4, acceptedAt: acceptedAt)])
    try await service.reviewCapture(through: 4)
    #expect(await service.overview.captureWidenings.isEmpty)
  }

  @Test(arguments: [
    ("    sites:\n      - host: code.example\n", "/clients/client-a/sites/code.example/host"),
    ("    apps:\n      - bundle: com.example.x\n", "/clients/client-a/apps/com.example.x/bundle"),
    ("ignoredSites:\n  - host: video.example\n", "/ignoredSites/video.example"),
    ("ignoredApps:\n  - com.example.game\n", "/ignoredApps/com.example.game"),
    ("capture:\n  windows: true\n", "/capture/windows"), ("capture:\n  chromeTabs: true\n", "/capture/chromeTabs"),
    ("capture:\n  excludedApps:\n    - com.example.chat\n", "/capture/excludedApps/com.example.chat"),
    ("capture:\n  excludedSites:\n    - bank.example\n", "/capture/excludedSites/bank.example"),
  ])
  func anEditOfOneNewKeyAloneIsTheNoticeAndASaveOfTheAppKeepsIt(lines: String, path: String) async throws {
    let first = handText(rate: "100")
    let bench = try ServiceBench([(sample(rate: 100), first)], file: first, kept: first)
    let service = try await started(bench)
    _ = try await edit(first + lines, bench, service)
    #expect(await service.overview.notice?.version == 2)
    #expect(await service.overview.notice?.changes.map(\.path) == [path])
    let edited = try #require(bench.store.versions.last?.document)
    let saved = edited.replacing(settings: sample(rate: 100).settings, ignoredFolders: ["/example/play"])
    #expect(try await service.submit(saved, appliesFrom: nil, versionInForce: 2) == .accepted(version: 3))
    #expect(try document(read(bench.disk.text() ?? "")) == saved)
    #expect(bench.store.versions.last?.document == saved)
  }

  private enum Trouble: CaseIterable {
    case invalid, missing, conflict
  }

  @Test(arguments: 0..<300 as Range<UInt64>)
  func noFileThatIsNotAcceptedChangesWhatIsRecorded(seed: UInt64) async throws {
    var random = SeededGenerator(seed: seed)
    let inForce = CaptureSettings(
      windows: Bool.random(using: &random), chromeTabs: Bool.random(using: &random),
      excludedApps: ["com.example.chat"], excludedSites: ["bank.example"])
    let other = CaptureSettings(
      windows: !inForce.windows, chromeTabs: !inForce.chromeTabs, excludedApps: [], excludedSites: [])
    let first = handText(rate: "100", capture: inForce)
    let bench = try ServiceBench(
      [(sample(rate: 100).replacing(capture: inForce), first)], file: first, kept: first)
    bench.disk.keepSilent(true)
    var service = try await started(bench)
    var steps: [Trouble] = []
    for number in 1...Int.random(in: 3...9, using: &random) {
      let trouble = Trouble.allCases.randomElement(using: &random) ?? .invalid
      steps.append(trouble)
      bench.disk.fail(Bool.random(using: &random) ? [.config] : [])
      switch trouble {
      case .invalid:
        bench.disk.save(handText(rate: "-\(number)", capture: other))
        try await service.look()
        #expect(await [.invalid, .conflict].contains(service.overview.state), "\(steps)")
      case .missing:
        bench.disk.save(nil)
        try await service.look()
      case .conflict:
        bench.disk.fail([])
        if await service.overview.state == .invalid { _ = try await service.restoreShownFile() }
        if await service.overview.state != .conflict {
          bench.disk.fail([.config])
          let saved = sample(rate: Decimal(100 + number)).replacing(capture: inForce)
          #expect(
            try await service.submit(saved, appliesFrom: nil, versionInForce: bench.store.versions.count)
              == .accepted(version: bench.store.versions.count),
            "\(steps)")
        }
        bench.disk.save(handText(rate: "\(200 + number)", capture: other))
        try await service.look()
        #expect(await service.overview.state == .conflict, "\(steps)")
      }
      if Bool.random(using: &random) { service = try await started(bench) }
      #expect(await service.overview.capture == inForce, "\(steps)")
      #expect(await service.overview.captureWidenings.allSatisfy { $0.version == 1 }, "\(steps)")
      #expect(bench.store.versions.allSatisfy { $0.document.capture == inForce }, "\(steps)")
    }
  }
}
