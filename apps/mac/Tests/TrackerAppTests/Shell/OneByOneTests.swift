import Testing

@testable import TrackerApp

@MainActor @Suite struct OneByOneTests {
  @Test func piecesOfWorkRunInTheOrderTheyWereStarted() async {
    let reads = OneByOne()
    let log = SharedValue<[String]>([])
    let first = Task { await reads.run { log.value += ["first"] } }
    let second = Task { await reads.run { log.value += ["second"] } }
    await first.value
    await second.value
    #expect(log.value == ["first", "second"])
  }

  @Test func aPieceOfWorkWaitsForAnEarlierOneThatTakesLonger() async {
    let reads = OneByOne()
    let log = SharedValue<[String]>([])
    let (started, reportStarted) = AsyncStream<Void>.makeStream()
    let (gate, openGate) = AsyncStream<Void>.makeStream()
    let first = Task {
      await reads.run {
        log.value += ["first starts"]
        reportStarted.yield(())
        for await _ in gate {}
        log.value += ["first ends"]
      }
    }
    for await _ in started { break }
    let second = Task { await reads.run { log.value += ["second"] } }
    for _ in 0..<10 { await Task.yield() }
    openGate.finish()
    await first.value
    await second.value
    #expect(log.value == ["first starts", "first ends", "second"])
  }
}
