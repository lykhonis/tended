import Foundation
import Synchronization
import Testing
import TrackerCore

@testable import TrackerCollect

@Suite struct SystemWindowsTests {
  private static let app = FrontApp(
    processID: 41, bundleID: "dev.example.editor", name: "Editor", declaresWebAddresses: false, manifestParent: nil,
    startAddress: nil)

  @Test func onlyTheFirstReadingWithoutThePermissionAsksForIt() {
    let prompts = Prompts()
    let windows = SystemWindows(mayRead: { _ in true }, isTrusted: prompts.refuse, appInFront: { nil })
    for _ in 0..<3 {
      #expect(throws: WindowReadFailure.noPermission) { try windows.window(of: Self.app) }
    }
    #expect(prompts.all.filter { $0 }.count == 1)
  }

  @Test func ofAnAppThatMayNotBeReadOnlyTheProcessIsAsked() {
    let asked = AskedNames()
    let windows = SystemWindows(
      mayRead: { $0 != 41 }, isTrusted: { _ in false }, appInFront: { SampleApp(asked: asked) })
    #expect(windows.frontApp() == nil)
    #expect(asked.all.isEmpty)
  }

  @Test func anAppThatMayBeReadIsNamed() {
    let asked = AskedNames()
    let windows = SystemWindows(
      mayRead: { $0 == 41 }, isTrusted: { _ in false }, appInFront: { SampleApp(asked: asked) })
    #expect(windows.frontApp()?.bundleID == "dev.example.editor")
    #expect(windows.frontApp()?.name == "Editor")
  }
}

private final class AskedNames: Sendable {
  private let names = Mutex<[String]>([])

  var all: [String] { names.withLock { $0 } }

  func add(_ name: String) { names.withLock { $0.append(name) } }
}

private struct SampleApp: AppInFront {
  let asked: AskedNames
  let processIdentifier: Int32 = 41

  var bundleIdentifier: String? { answer("identifier", "dev.example.editor") }
  var localizedName: String? { answer("name", "Editor") }
  var bundleURL: URL? {
    asked.add("bundle")
    return nil
  }

  private func answer(_ name: String, _ value: String) -> String {
    asked.add(name)
    return value
  }
}

private final class Prompts: Sendable {
  private let asked = Mutex<[Bool]>([])

  var all: [Bool] { asked.withLock { $0 } }

  func refuse(prompt: Bool) -> Bool {
    asked.withLock { $0.append(prompt) }
    return false
  }
}
