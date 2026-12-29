import Testing
import TrackerTestSupport

@Suite struct SeededGeneratorTests {
  @Test func sameSeedGivesSameSequence() {
    #expect(sequence(seed: 42) == sequence(seed: 42))
  }

  @Test func differentSeedsGiveDifferentSequences() {
    #expect(sequence(seed: 1) != sequence(seed: 2))
  }

  @Test func sequenceAdvances() {
    #expect(Set(sequence(seed: 42)).count == 100)
  }

  private func sequence(seed: UInt64) -> [UInt64] {
    var generator = SeededGenerator(seed: seed)
    return (0..<100).map { _ in generator.next() }
  }
}
