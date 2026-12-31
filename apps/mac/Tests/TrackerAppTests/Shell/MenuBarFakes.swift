import Testing

@testable import TrackerApp

final class FakeTicker: MenuBarTicking {
  enum Call { case start, stop }

  private(set) var calls: [Call] = []

  var isTicking: Bool { calls.last == .start }

  func start() { calls.append(.start) }
  func stop() { calls.append(.stop) }
  func forgetCalls() { calls = [] }
}

final class FakeReduceMotion: ReduceMotion {
  var isOn: Bool { didSet { for changed in listeners { changed() } } }
  private var listeners: [@MainActor () -> Void] = []

  init(isOn: Bool) { self.isOn = isOn }

  func onChange(_ changed: @escaping @MainActor () -> Void) { listeners.append(changed) }
}

final class FakeWait: Sendable {
  private struct Lengths {
    var asked: [Duration] = []
    var underWay: [Int: Duration] = [:]
    var over: Set<Int> = []
  }

  private let lengths = SharedValue(Lengths())

  var asked: [Duration] { lengths.value.asked }
  var underWay: [Duration] { lengths.value.underWay.values.sorted() }

  func wait(_ length: Duration) async throws {
    let own = begin(length)
    defer { lengths.update { $0.underWay[own] = nil } }
    while !lengths.value.over.contains(own) { try await Task.sleep(for: .milliseconds(2)) }
  }

  @MainActor func end(_ length: Duration, sourceLocation: SourceLocation = #_sourceLocation) async {
    await until { underWay.contains(length) }
    let ending = Set(lengths.value.underWay.filter { $0.value == length }.keys)
    guard !ending.isEmpty else {
      Issue.record("no wait of \(length) is under way", sourceLocation: sourceLocation)
      return
    }
    lengths.update { $0.over.formUnion(ending) }
    await until { ending.isDisjoint(with: lengths.value.underWay.keys) }
  }

  private func begin(_ length: Duration) -> Int {
    var own = 0
    lengths.update {
      own = $0.asked.count
      $0.asked.append(length)
      $0.underWay[own] = length
    }
    return own
  }
}

@MainActor struct MenuBarFakes {
  let ticker = FakeTicker()
  let reduceMotion: FakeReduceMotion
  let wait = FakeWait()

  init(reducesMotion: Bool = false) { reduceMotion = FakeReduceMotion(isOn: reducesMotion) }

  var parts: MenuBarParts { MenuBarParts(reduceMotion: reduceMotion, ticker: ticker, wait: wait.wait) }
}
