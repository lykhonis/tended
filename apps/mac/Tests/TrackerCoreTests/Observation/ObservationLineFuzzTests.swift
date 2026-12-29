import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct ObservationLineFuzzTests {
  @Test func randomBytesAlwaysGiveAResult() throws {
    var generator = SeededGenerator(seed: 1)
    for _ in 0..<20_000 {
      let length = Int.random(in: 0...200, using: &generator)
      try check(Data((0..<length).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }
  }

  @Test func changedValidLinesAlwaysGiveAResult() throws {
    var generator = SeededGenerator(seed: 2)
    for line in try SpoolLines.valid() {
      for _ in 0..<400 {
        var changed = line
        for _ in 0..<Int.random(in: 1...4, using: &generator) { change(&changed, using: &generator) }
        try check(changed)
      }
    }
  }

  private func change(_ line: inout Data, using generator: inout SeededGenerator) {
    guard let position = line.indices.randomElement(using: &generator) else { return }
    let byte = UInt8.random(in: .min ... .max, using: &generator)
    switch Int.random(in: 0..<4, using: &generator) {
    case 0: line[position] = byte
    case 1: line.insert(byte, at: position)
    case 2: line.remove(at: position)
    default: line = Data(line[..<position])
    }
  }

  private func check(_ line: Data) throws {
    switch ObservationLine.parse(line) {
    case .skipped(let reason):
      #expect(reason != .damaged)
    case .observation(let observation):
      #expect(try ObservationLine.parse(SpoolLines.encode(observation)) == .observation(observation))
    }
  }
}
