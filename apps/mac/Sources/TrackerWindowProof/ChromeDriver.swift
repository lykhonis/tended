import CoreServices
import Foundation
import TrackerCollect

enum AutomationAnswer: Equatable {
  case allowed, refused, notAnswered
  case unclear(Int)
}

protocol ChromeDriving: Sendable {
  func automation(for processID: Int32) async -> AutomationAnswer
  func perform(_ command: ChromeCommand, in processID: Int32) async -> Result<String?, AppleEventFailure>
}

struct ChromeDriver: ChromeDriving {
  typealias Ask = @Sendable (_ processID: Int32) -> AutomationAnswer

  private static let commandLimit = Duration.seconds(5)
  private static let questionLimit = Duration.seconds(PermissionWait.seconds)

  private let sender: AppleEventSender
  private let questions: ProcessRequests
  private let ask: Ask

  init(mayRead: @escaping @Sendable (_ processID: Int32) -> Bool) {
    self.init(
      sender: AppleEventSender(mayRead: mayRead), questions: ProcessRequests(mayRead: { _ in true }),
      ask: Self.askSystem)
  }

  init(sender: AppleEventSender, questions: ProcessRequests, ask: @escaping Ask) {
    self.sender = sender
    self.questions = questions
    self.ask = ask
  }

  func automation(for processID: Int32) async -> AutomationAnswer {
    let ask = ask
    let end = questions.end(in: Self.questionLimit)
    switch await questions.answer(of: processID, until: end, by: { _ in ask(processID) }) {
    case .success(let answer): return answer
    case .failure: return .notAnswered
    }
  }

  func perform(_ command: ChromeCommand, in processID: Int32) async -> Result<String?, AppleEventFailure> {
    await sender.send(command.event, to: processID, until: sender.end(in: Self.commandLimit)).map { answer in
      if case .object(let id) = answer { id } else { nil }
    }
  }

  private static func askSystem(_ processID: Int32) -> AutomationAnswer {
    let target = NSAppleEventDescriptor(processIdentifier: processID)
    let status = Int(AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true))
    switch status {
    case Int(noErr): return .allowed
    case errAEEventNotPermitted: return .refused
    default: return .unclear(status)
    }
  }
}
