import Foundation
import TrackerCore

struct CostRow {
  private static let highestLoad = 0.005
  private static let secondsInFront: Int64 = 30

  let parts: RowParts
  let minutes: Int

  private var stage: Stage { parts.stage }
  private var files: ProofFiles { stage.files }

  func run() async throws -> [PartResult] {
    let switching = try await parts.part("Switching", recording: "switching", needing: .textEdit, measure)
    let titles = PartResult(
      name: "A title that changes several times a second", outcome: .skipped,
      seen: "Not started, because it needs a terminal. The interval for titles is not known yet")
    return [switching, titles]
  }

  private func measure() async throws -> Finding {
    let other =
      stage.isInstalled(.vsCode)
      ? try files.editor([files.project, files.projectFile]) : files.text([files.otherText])
    var started: [Int32] = []
    for launch in [files.text([files.firstText]), other] {
      let isOfApp: (ShownWindow) -> Bool = { $0.app == launch.app.bundleIdentifier && $0.title != nil }
      switch try await stage.start(launch, until: isOfApp) {
      case .failure(let failure): return .failed("\(launch.app.name): \(failure.words)")
      case .success(let app):
        if case .missed = app.sighting { return .failed("\(launch.app.name): its window was not seen") }
        started.append(app.processID)
      }
    }
    return try await switchBetween(started)
  }

  private func switchBetween(_ apps: [Int32]) async throws -> Finding {
    let mark = await stage.watch.count
    let start = stage.system.now()
    let end = start + Int64(minutes) * 60_000
    let startLoad = stage.system.processorSeconds()
    var turn = 0
    while stage.system.now() < end {
      guard await stage.bringToFront(apps[turn % apps.count]) else {
        return .failed("An app could not be brought to the front")
      }
      let left = end - stage.system.now()
      try await stage.system.pause(.milliseconds(min(left, Self.secondsInFront * 1000)))
      turn += 1
    }
    let seconds = Double(stage.system.now() - start) / 1000
    let load = (stage.system.processorSeconds() - startLoad) / seconds
    let rows = await stage.watch.sights(from: mark).map { (at: $0.reading.timed.at, front: $0.front) }
    return Self.finding(load: load, minutes: minutes, changes: MinuteChanges.most(in: rows, from: start))
  }

  private static func finding(load: Double, minutes: Int, changes: Int) -> Finding {
    let percent = String(format: "%.2f%%", load * 100)
    let seen = "\(percent) of one core over \(minutes) minutes. At most \(changes) changes a minute"
    guard changes > 0 else { return .failed("\(seen). No change of app was told") }
    return load < highestLoad ? .passed(seen) : .failed(seen)
  }
}
