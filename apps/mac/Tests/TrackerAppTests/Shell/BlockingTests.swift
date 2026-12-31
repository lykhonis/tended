import Foundation
import Testing

@testable import TrackerApp

@MainActor @Suite struct BlockingTests {
  @TaskLocal private nonisolated static var note = "none"

  @Test func aSleepGoesOnWhileMoreCallsWaitThanThereAreCores() async {
    let count = ProcessInfo.processInfo.activeProcessorCount + 2
    let isHeld = SharedValue(true)
    let (begun, ended) = (SharedValue(0), SharedValue(0))
    let calls = (0..<count).map { _ in
      Task {
        await Blocking.run {
          begun.update { $0 += 1 }
          hold { isHeld.value }
          ended.update { $0 += 1 }
        }
      }
    }
    await until { begun.value == count }
    try? await Task.sleep(for: .milliseconds(10))
    #expect(begun.value == count && ended.value == 0)
    isHeld.value = false
    for call in calls { await call.value }
    #expect(ended.value == count)
  }

  @Test func theWorkIsNeverOnTheMainThread() async {
    #expect(await Blocking.run { Thread.isMainThread } == false)
  }

  @Test func theValueAndTheErrorOfTheWorkComeThrough() async {
    #expect(await Blocking.run { 7 } == 7)
    do throws(SampleError) {
      try await Blocking.run { () throws(SampleError) in throw SampleError("no disk") }
      Issue.record("The error did not come through")
    } catch {
      #expect(error == SampleError("no disk"))
    }
  }

  @Test(arguments: [TaskPriority.high, .low])
  func theWorkHasThePriorityOfItsCaller(priority: TaskPriority) async {
    let isOver = SharedValue(false)
    let found = SharedValue<(task: TaskPriority, thread: qos_class_t)?>(nil)
    Task(priority: priority) {
      let read = await Blocking.run { (task: Task.currentPriority, thread: qos_class_self()) }
      found.value = read
      isOver.value = true
    }
    await until { isOver.value }
    #expect(found.value?.task == priority)
    // The queue can lend the work a thread of a higher priority that is just free.
    #expect(found.value.map { $0.thread.rawValue >= UInt32(priority.rawValue) } == true)
  }

  @Test func theWorkSeesTheTaskOfItsCaller() async {
    let task = Task {
      await Self.$note.withValue("of the caller") {
        withUnsafeCurrentTask { $0?.cancel() }
        return await Blocking.run { (note: Self.note, isCancelled: Task.isCancelled) }
      }
    }
    let seen = await task.value
    #expect(seen.note == "of the caller" && seen.isCancelled)
  }
}
