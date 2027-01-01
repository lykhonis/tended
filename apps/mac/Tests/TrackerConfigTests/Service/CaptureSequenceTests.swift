import Foundation
import Testing
import TrackerConfig
import TrackerCore
import TrackerTestSupport

private struct WideningModel {
  private struct Version {
    let number: Int
    let capture: CaptureSettings
  }

  private var counted: [Version] = []
  private(set) var listed: [CaptureWidening] = []

  var capture: CaptureSettings { counted.last?.capture ?? .defaults }
  var versionInForce: Int? { counted.last?.number }

  mutating func accept(_ number: Int, _ after: CaptureSettings, fromFileAt acceptedAt: Int64?) {
    if let acceptedAt { listed += widenings(number, from: capture, to: after, at: acceptedAt) }
    counted.append(Version(number: number, capture: after))
  }

  mutating func undo(from number: Int) {
    counted.removeAll { $0.number >= number }
    listed.removeAll { $0.version >= number }
  }

  mutating func review(through number: Int) { listed.removeAll { $0.version <= number } }

  private func widenings(
    _ number: Int, from before: CaptureSettings, to after: CaptureSettings, at acceptedAt: Int64
  ) -> [CaptureWidening] {
    var changes: [ConfigChange] = []
    if after.windows, !before.windows {
      changes.append(ConfigChange(path: "/capture/windows", before: "false", after: "true"))
    }
    if after.chromeTabs, !before.chromeTabs {
      changes.append(ConfigChange(path: "/capture/chromeTabs", before: "false", after: "true"))
    }
    let apps = after.excludedApps.map { $0.lowercased() }
    for app in before.excludedApps
    where !apps.contains(where: { app.lowercased() == $0 || app.lowercased().hasPrefix("\($0).") }) {
      changes.append(ConfigChange(path: "/capture/excludedApps/\(app)", before: app, after: nil))
    }
    for site in before.excludedSites
    where !after.excludedSites.contains(where: { site == $0 || site.hasSuffix(".\($0)") }) {
      changes.append(ConfigChange(path: "/capture/excludedSites/\(site)", before: site, after: nil))
    }
    return changes.compactMap { CaptureWidening(version: number, acceptedAt: acceptedAt, change: $0) }
  }
}

@Suite struct CaptureSequenceTests {
  private static let apps = [["com.example.app", "com.Example.App"], ["com.example.app.helper"], ["com.example.chat"]]
  private static let sites = ["bank.example", "mail.bank.example", "a.mail.bank.example", "shop.example"]

  @Test(arguments: 0..<1000 as Range<UInt64>)
  func theListHoldsWhatTheFileWidenedUntilItIsReviewedOrUndone(seed: UInt64) async throws {
    var random = SeededGenerator(seed: seed)
    func isLucky(_ outOf: Int) -> Bool { Int.random(in: 0..<outOf, using: &random) == 0 }
    func capture() -> CaptureSettings {
      CaptureSettings(
        windows: isLucky(2), chromeTabs: isLucky(2),
        excludedApps: Self.apps.filter { _ in isLucky(2) }.compactMap { $0.randomElement(using: &random) },
        excludedSites: Self.sites.filter { _ in isLucky(2) })
    }

    let bench = try ServiceBench()
    bench.disk.keepSilent(true)
    var model = WideningModel()
    let first = seed.isMultiple(of: 2) ? capture().replacing(windows: true) : nil
    if let first { bench.disk.save(handText(rate: "100", capture: first)) }
    var service = bench.service()
    try await service.start()
    let stored = try #require(bench.store.versions.first)
    #expect(stored.origin == (first == nil ? .app : .file))
    model.accept(1, first ?? .defaults, fromFileAt: first == nil ? nil : stored.acceptedAt)
    var steps = ["start with \(first.map { "\($0)" } ?? "nothing")"]

    func expectModel() async {
      let overview = await service.overview
      #expect(overview.captureWidenings == model.listed, "after \(steps)")
      #expect(overview.capture == model.capture, "after \(steps)")
      #expect(overview.versionInForce == model.versionInForce, "after \(steps)")
    }
    await expectModel()

    for number in 1...Int.random(in: 4...20, using: &random) {
      bench.clock.pass(milliseconds: 1_000)
      let next = bench.store.versions.count + 1
      let after = isLucky(2) ? model.capture : capture()
      switch Int.random(in: 0..<10, using: &random) {
      case 0...3:
        steps.append("edit to \(after)")
        bench.disk.save(handText(rate: "\(100 + number)", capture: after, note: "edit \(number)"))
        try await service.look()
        try #require(bench.store.versions.count == next, "after \(steps)")
        model.accept(next, after, fromFileAt: bench.store.versions[next - 1].acceptedAt)
      case 4, 5:
        steps.append("save of the app to \(after)")
        let before = await service.overview.captureWidenings
        let saved = sample(rate: Decimal(100 + number)).replacing(capture: after)
        #expect(
          try await service.submit(saved, appliesFrom: nil, versionInForce: model.versionInForce)
            == .accepted(version: next), "after \(steps)")
        #expect(await service.overview.captureWidenings == before, "after \(steps)")
        model.accept(next, after, fromFileAt: nil)
      case 6:
        guard let inForce = model.versionInForce else { continue }
        steps.append("undo \(inForce)")
        guard case .undone = try await service.undo(version: inForce, versionInForce: inForce) else {
          Issue.record("\(inForce) was not undone after \(steps)")
          return
        }
        model.undo(from: inForce)
      case 7:
        let version = Int.random(in: 1..<next, using: &random)
        steps.append("review through \(version)")
        try await service.reviewCapture(through: version)
        model.review(through: version)
      default:
        steps.append("new service")
        service = bench.service()
        try await service.start()
      }
      await expectModel()
    }
  }
}
