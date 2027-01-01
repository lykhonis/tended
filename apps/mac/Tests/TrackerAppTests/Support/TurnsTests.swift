import Testing

@Suite struct TurnsTests {
  @Test func oneWorksAtATimeAlsoAfterAFailure() async {
    let turns = Turns()
    let working = SharedValue(0)
    let most = SharedValue(0)
    let done = SharedValue(0)
    await withTaskGroup { group in
      for index in 0..<20 {
        group.addTask {
          try? await turns.alone {
            working.update { $0 += 1 }
            most.update { $0 = max($0, working.value) }
            await Task.yield()
            working.update { $0 -= 1 }
            done.update { $0 += 1 }
            if index.isMultiple(of: 3) { throw CancellationError() }
          }
        }
      }
    }
    #expect(most.value == 1 && done.value == 20)
  }
}
