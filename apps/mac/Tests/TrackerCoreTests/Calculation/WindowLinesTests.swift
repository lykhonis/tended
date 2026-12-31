import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct WindowLinesTests {
  private static let fronts: [WindowFront] = [
    .shown(
      ShownWindow(
        app: "com.example.editor", appName: "Editor", title: "notes.txt", document: "/work/a/notes.txt",
        documentKind: .file, address: nil, webApp: nil)),
    .withheld, .none,
  ]

  private func expectSameResultWithWindows(_ input: CalculationInput) throws {
    var observations = input.observations
    for (place, observation) in input.observations.enumerated() {
      for (step, front) in Self.fronts.enumerated() {
        let window = Observation(
          id: "window-\(place)-\(step)", source: .window, at: observation.at + Int64((place + step) % 3) - 1,
          sessionID: nil, data: .windowFront(front))
        try window.validate()
        observations.append(window)
      }
    }
    try #require(observations.count > input.observations.count)
    let withWindows = CalculationInput(
      observations: observations, imports: input.imports, appRuns: input.appRuns, corrections: input.corrections,
      config: input.config, range: input.range, now: input.now)
    #expect(Calculation.run(withWindows) == Calculation.run(input))
  }

  @Test(arguments: 0..<150 as Range<UInt64>)
  func linesOfWindowsLeaveARandomDayAsItIs(seed: UInt64) throws {
    var random = RandomBilling(seed: seed)
    let day = random.day()
    try expectSameResultWithWindows(
      CalculationInput(
        observations: day.observations, imports: [], appRuns: day.appRuns, corrections: day.corrections,
        config: day.config, range: RandomAttention.whole, now: day.now))
  }

  @Test func linesOfWindowsLeaveEveryFixtureDayAsItIs() throws {
    let files = try FileManager.default.contentsOfDirectory(
      at: Fixtures.url("days"), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    try #require(!files.isEmpty)
    for file in files {
      try expectSameResultWithWindows(JSONDecoder().decode(CalculationInput.self, from: Data(contentsOf: file)))
    }
  }
}
