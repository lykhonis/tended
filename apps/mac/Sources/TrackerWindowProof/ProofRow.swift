enum ProofRow: Int, CaseIterable {
  case permissionSurvives = 1
  case frontWindow
  case editor
  case terminal
  case tabByAccessibility
  case tabByAppleEvents
  case privateWindow
  case cost
  case changeInBrowser
  case webApp
  case monitor
  case libraryInjection

  var needsTheOwnersLook: Bool { self == .tabByAccessibility }

  var assumption: String {
    switch self {
    case .permissionSurvives: "A permission survives a rebuild when the signature is stable"
    case .frontWindow: "The front window can be read and followed"
    case .editor: "An editor window names its file"
    case .terminal: "A terminal window names its folder, and the folder is stored"
    case .tabByAccessibility: "Accessibility alone reads Chrome's tab, without harm"
    case .tabByAppleEvents: "Apple Events read Chrome's tab, and only of a normal window"
    case .privateWindow: "A private window and an excluded page are never recorded"
    case .cost: "Listening costs little"
    case .changeInBrowser: "A change inside Chrome is noticed"
    case .webApp: "A web app is told from other apps"
    case .monitor: "The monitor stores only what the rules allow"
    case .libraryInjection: "A hardened app takes in no library that the environment names"
    }
  }
}

enum RowOutcome: String {
  case passed, failed, skipped
}

struct RowResult {
  let row: ProofRow
  let outcome: RowOutcome
  let seen: String
}
