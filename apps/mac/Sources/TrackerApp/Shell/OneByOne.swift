/// Does one piece of work after the other, so the result of an older one never replaces that of a newer one.
@MainActor
final class OneByOne {
  private var last: Task<Void, Never>?

  func run(_ work: @escaping @MainActor () async -> Void) async {
    let previous = last
    let task = Task {
      await previous?.value
      await work()
    }
    last = task
    await task.value
  }
}
